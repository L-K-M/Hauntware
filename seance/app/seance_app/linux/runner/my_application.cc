#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#include "flutter/generated_plugin_registrant.h"
#include "settings_window.h"
#include "window_title.h"

// The product name, not the binary's (seance_app). GTK takes UTF-8, so the
// accent can stay; only bundle file names need to be ASCII.
constexpr char kWindowTitle[] = "Séance";

// The first-launch size; afterwards the Dart side restores the saved window.
constexpr int kDefaultWindowWidth = 1280;
constexpr int kDefaultWindowHeight = 800;

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// The main window, not Settings: Settings is transient for it, and a
// link's review dialog belongs to the main window.
static GtkWindow* main_window(GtkApplication* application) {
  for (GList* cursor = gtk_application_get_windows(application);
       cursor != nullptr; cursor = cursor->next) {
    GtkWindow* window = GTK_WINDOW(cursor->data);
    if (gtk_window_get_transient_for(window) != nullptr) {
      continue;
    }
    return window;
  }
  return nullptr;
}

// Implements GApplication::activate. Séance is single-instance
// (docs/design/suite-links.md section 7): a second launch, or a
// seance:// link, activates the running one, which raises its window
// instead of opening another engine over the same stores (STORE-02).
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* existing = main_window(GTK_APPLICATION(application));
  if (existing != nullptr) {
    gtk_window_present(existing);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));

  window_title_apply(window, kWindowTitle);

  gtk_window_set_default_size(window, kDefaultWindowWidth,
                              kDefaultWindowHeight);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Transparent, so the GTK window background (which follows the desktop's
  // light/dark theme) shows through during a resize instead of the
  // template's black flash.
  gdk_rgba_parse(&background_color, "#00000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  settings_window_install(GTK_APPLICATION(application), window, view);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  // Not handled here: GApplication goes on to forward the arguments to
  // the primary instance's command-line handler, where app_links reads a
  // seance:// link.
  return FALSE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

// The id Séance registers on the session bus. A Flatpak may own only names
// under its own id, and Séance's is still the older com.lkm.seance_app, so
// registering as APPLICATION_ID fails there and nothing starts.
static const char* application_id() {
  const char* flatpak_id = g_getenv("FLATPAK_ID");
  // Every Flatpak sandbox has this file; the variable alone may be inherited.
  if (flatpak_id != nullptr &&
      g_file_test("/.flatpak-info", G_FILE_TEST_EXISTS)) {
    return flatpak_id;
  }
  return APPLICATION_ID;
}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(application_id());

  return MY_APPLICATION(g_object_new(
      my_application_get_type(), "application-id", application_id(), "flags",
      G_APPLICATION_HANDLES_COMMAND_LINE | G_APPLICATION_HANDLES_OPEN,
      nullptr));
}
