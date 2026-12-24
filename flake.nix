{
  description = "Wild OS apps, built and run outside the distro";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system: f system);
    in
    {
      packages = forAllSystems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          lib = pkgs.lib;
          qt = pkgs.qt6;
          kde = pkgs.kdePackages;

          fluent-icons = pkgs.stdenv.mkDerivation {
            pname = "wildos-fluent-icons";
            version = "c8a244f";
            src = ./packages/wildos-fluent-icons;
            dontConfigure = true;
            buildPhase = ''
              tar -xzf Fluent-icon-theme-*.tar.gz
            '';
            installPhase = ''
              mkdir -p $out/share/icons
              bash Fluent-icon-theme-*/install.sh --dest $out/share/icons yellow
              find $out/share/icons -name 'brave*' -delete
              find $out/share/icons -path '*/apps/*' \( -name 'steam*' -o -name 'com.valvesoftware.Steam*' \) -delete
              find $out/share/icons -xtype l -delete
              rm -f $out/share/icons/*/icon-theme.cache
              # Qt looks up "hicolor" when no platform theme chooses one, so
              # shipping Fluent under that name makes the bundle's icons the
              # default without any theme configuration.
              mv $out/share/icons/Fluent-yellow $out/share/icons/hicolor
              sed -i 's/^Inherits=hicolor$/Inherits=/' $out/share/icons/hicolor/index.theme
              for d in Fluent-yellow-light Fluent-yellow-dark; do
                sed -i 's/Inherits=Fluent-yellow/Inherits=hicolor/' $out/share/icons/$d/index.theme
                for l in scalable scalable@2x scalable@3x; do
                  if [ -L "$out/share/icons/$d/$l" ]; then ln -sfn ../hicolor/scalable "$out/share/icons/$d/$l"; fi
                done
              done
            '';
          };

          wildos-fonts = pkgs.stdenv.mkDerivation {
            pname = "wildos-fonts";
            version = "0.1.0";
            src = ./packages/wildos-branding/files/fonts;
            dontConfigure = true;
            dontBuild = true;
            installPhase = ''
              mkdir -p $out/share/fonts/truetype
              cp -r albert-sans $out/share/fonts/truetype/
            '';
          };

          wildos-ui = pkgs.stdenv.mkDerivation {
            pname = "wildos-ui";
            version = "0.1.0";
            src = ./packages/wildos-ui;
            nativeBuildInputs = [
              pkgs.cmake
              pkgs.ninja
              qt.wrapQtAppsHook
              qt.qttools
              kde.extra-cmake-modules
            ];
            buildInputs = [
              qt.qtbase
              qt.qtdeclarative
              qt.qtshadertools
              kde.kconfig
              kde.kwindowsystem
            ];
            cmakeFlags = [
              "-DWILDOS_UI_GALLERY=OFF"
              "-DWILDOS_UI_TESTS=OFF"
            ];
          };

          wildos-files = pkgs.stdenv.mkDerivation {
            pname = "wildos-files";
            version = "0.1.0";
            src = ./packages/wildos-files;

            postPatch = ''
              substituteInPlace CMakeLists.txt \
                --replace-fail "DESTINATION /etc/xdg" "DESTINATION etc/xdg"
            '';

            nativeBuildInputs = [
              pkgs.cmake
              pkgs.ninja
              pkgs.pkg-config
              qt.wrapQtAppsHook
              qt.qttools
              kde.extra-cmake-modules
            ];
            buildInputs = [
              qt.qtbase
              qt.qtdeclarative
              qt.qtsvg
              qt.qtmultimedia
              qt.qtwebengine
              qt.qtwayland
              kde.kio
              kde.ki18n
              kde.solid
              kde.kconfig
              kde.kcoreaddons
              kde.kservice
              kde.kwindowsystem
              kde.purpose
              kde.karchive
              kde.kfilemetadata
              pkgs.libarchive
              pkgs.libseccomp
              wildos-ui
              fluent-icons
              wildos-fonts
              kde.kio-extras
              pkgs.jetbrains-mono
            ];
            cmakeFlags = [ "-DWILDOS_FILES_TESTS=OFF" ];

            qtWrapperArgs = [
              "--prefix XDG_DATA_DIRS : ${lib.makeSearchPath "share" [ fluent-icons wildos-fonts kde.kio-extras pkgs.jetbrains-mono ]}"
            ];
          };
        in
        {
          inherit fluent-icons wildos-fonts wildos-ui wildos-files;
          default = wildos-files;
        });

      apps = forAllSystems (system: {
        default = {
          type = "app";
          program = "${self.packages.${system}.wildos-files}/bin/wildos-files";
        };
      });

      devShells = forAllSystems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            inputsFrom = [
              self.packages.${system}.wildos-ui
              self.packages.${system}.wildos-files
            ];
          };
        });
    };
}