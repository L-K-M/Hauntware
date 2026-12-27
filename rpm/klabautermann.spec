# The .rpm carries the files of the .deb. scripts/build-rpm.sh passes their
# directory as payload and the version as deb_version. It finds the linked
# libraries itself; only package:jni's JVM is optional, because the plugin
# loads it on demand and Linux builds never do.
%global optional_libraries libjvm[.]so

Name:           klabautermann
Version:        %{deb_version}
Release:        1
Summary:        Agentless server and Docker manager (preview)
License:        Unlicense AND LicenseRef-Bundled-Flutter
URL:            https://github.com/L-K-M/Hauntware

%description
Preview build of the fleet manager for servers and Docker over SSH:
monitor hosts, read the Docker Engine, and run previewed, confirmed
operations, without installing an agent on the hosts.
The kobold that keeps the ship's engines lit.

%install
mkdir -p %{buildroot}
cp -a %{payload}/. %{buildroot}/

%files
%{_bindir}/klabautermann
/usr/lib/klabautermann
%{_datadir}/applications/ch.lkmc.klabautermann.desktop
%{_datadir}/icons/hicolor/*/apps/klabautermann.png
%dir %{_datadir}/doc/klabautermann
%license %{_datadir}/doc/klabautermann/copyright
%license %{_datadir}/doc/klabautermann/Third-Party-Notices.txt
