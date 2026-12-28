# The .rpm carries the files of the .deb. scripts/build-rpm.sh passes their
# directory as payload and the version as deb_version. It finds the linked
# libraries itself; only package:jni's JVM is optional, because the plugin
# loads it on demand and Linux builds never do.
%global optional_libraries libjvm[.]so

Name:           planchette
Version:        %{deb_version}
Release:        1
Summary:        Cross-platform text editor
License:        Unlicense AND LicenseRef-Bundled-Flutter
URL:            https://github.com/L-K-M/Hauntware

%description
Text editor for macOS, Windows, Linux, and Android, built as a sibling of
Séance and Poltergeist.
The pointer that spells it out.

%install
mkdir -p %{buildroot}
cp -a %{payload}/. %{buildroot}/

%files
%{_bindir}/planchette
/usr/lib/planchette
%{_datadir}/applications/ch.lkmc.planchette.desktop
%{_datadir}/icons/hicolor/*/apps/planchette.png
%dir %{_datadir}/doc/planchette
%license %{_datadir}/doc/planchette/copyright
%license %{_datadir}/doc/planchette/Third-Party-Notices.txt
