# The .rpm carries the files of the .deb. scripts/build-rpm.sh passes their
# directory as payload and the version as deb_version. It finds the linked
# libraries itself; only package:jni's JVM is optional, because the plugin
# loads it on demand and Linux builds never do.
%global optional_libraries libjvm[.]so

Name:           seance
Version:        %{deb_version}
Release:        1
Summary:        Personal cross-platform SSH client
License:        Unlicense AND LicenseRef-Bundled-Flutter
URL:            https://github.com/L-K-M/Hauntware

%description
SSH client with trust-on-first-use host keys, an E2E-encrypted optional
sync server, SFTP file browsing, and a built-in LLM assistant.
You summon remote machines and talk to them.

%install
mkdir -p %{buildroot}
cp -a %{payload}/. %{buildroot}/

%files
%{_bindir}/seance
/usr/lib/seance
%{_datadir}/applications/ch.lkmc.seance.desktop
%{_datadir}/icons/hicolor/*/apps/seance.png
%dir %{_datadir}/doc/seance
%license %{_datadir}/doc/seance/copyright
%license %{_datadir}/doc/seance/Third-Party-Notices.txt
