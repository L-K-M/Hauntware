# The .rpm carries the files of the .deb. scripts/build-rpm.sh passes their
# directory as payload and the version as deb_version. It finds the linked
# libraries itself; only package:jni's JVM is optional, because the plugin
# loads it on demand and Linux builds never do.
%global optional_libraries libjvm[.]so

Name:           poltergeist
Version:        %{deb_version}
Release:        1
Summary:        Two-pane file transfer client
License:        Unlicense AND LicenseRef-Bundled-Flutter
URL:            https://github.com/L-K-M/Hauntware
# Runs gio to move files to the trash.
Requires:       /usr/bin/gio

%description
Dual-pane file manager and transfer client (SFTP first) with tabs per
pane, a bookmarks sidebar, previewable sync, and a built-in editor.
The ghost that moves your files.

%install
mkdir -p %{buildroot}
cp -a %{payload}/. %{buildroot}/

%files
%{_bindir}/poltergeist
/usr/lib/poltergeist
%{_datadir}/applications/ch.lkmc.poltergeist.desktop
%{_datadir}/icons/hicolor/*/apps/poltergeist.png
%dir %{_datadir}/doc/poltergeist
%license %{_datadir}/doc/poltergeist/copyright
%license %{_datadir}/doc/poltergeist/Third-Party-Notices.txt
