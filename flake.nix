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

          # Mail is written against the library versions Debian ships, and
          # nixpkgs has moved past both APIs, so pin them here.
          litehtml-06 = pkgs.litehtml.overrideAttrs {
            version = "0.6";
            src = pkgs.fetchFromGitHub {
              owner = "litehtml";
              repo = "litehtml";
              rev = "v0.6";
              hash = "sha256-9571d3k8RkzEpMWPuIejZ7njLmYstSwFUaSqT3sk6uQ=";
            };
          };
          eds-356 = pkgs.evolution-data-server.overrideAttrs {
            version = "3.56.2";
            src = pkgs.fetchurl {
              url = "mirror://gnome/sources/evolution-data-server/3.56/evolution-data-server-3.56.2.tar.xz";
              hash = "sha256-307CmVDymnbqxvvg+BTEjSzvfT/bkFACpKiD3XYc6Tw=";
            };
            # Both patches target 3.60 code; the gsettings one is replaced
            # by the wrapper's XDG_DATA_DIRS anyway.
            patches = [ ];
            prePatch = "";
          };

          # Every app is a Qt Quick program over WildOS.UI, wrapped with the
          # bundle's icons and fonts; each adds only what it needs on top.
          wildosApp = { name, extraInputs ? [ ], extraDataDirs ? [ ], cmakeFlags ? [ ], postPatch ? "", nixCflags ? "", extraWrapperArgs ? [ ] }:
            pkgs.stdenv.mkDerivation {
              pname = "wildos-${name}";
              version = "0.1.0";
              src = ./packages/wildos-${name};
              inherit postPatch cmakeFlags;
              NIX_CFLAGS_COMPILE = nixCflags;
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
                qt.qtwayland
                kde.kconfig
                kde.kwindowsystem
                wildos-ui
                fluent-icons
                wildos-fonts
              ] ++ extraInputs;
              qtWrapperArgs = [
                "--prefix XDG_DATA_DIRS : ${lib.makeSearchPath "share" ([ fluent-icons wildos-fonts ] ++ extraDataDirs)}"
              ] ++ extraWrapperArgs;
            };

          apps = {
            files = wildosApp {
              name = "files";
              extraInputs = [
                qt.qtmultimedia
                qt.qtwebengine
                kde.kio
                kde.ki18n
                kde.solid
                kde.kcoreaddons
                kde.kservice
                kde.purpose
                kde.karchive
                kde.kfilemetadata
                pkgs.libarchive
                pkgs.libseccomp
                kde.kio-extras
                pkgs.jetbrains-mono
              ];
              extraDataDirs = [ kde.kio-extras pkgs.jetbrains-mono ];
              cmakeFlags = [ "-DWILDOS_FILES_TESTS=OFF" ];
              postPatch = ''
                substituteInPlace CMakeLists.txt \
                  --replace-fail "DESTINATION /etc/xdg" "DESTINATION etc/xdg"
              '';
            };
            notes = wildosApp {
              name = "notes";
              extraInputs = [ kde.kdbusaddons ];
            };
            archive = wildosApp {
              name = "archive";
              extraInputs = [ kde.kdbusaddons pkgs.libarchive ];
            };
            terminal = wildosApp {
              name = "terminal";
              extraInputs = [ pkgs.lxqt.qtermwidget ];
            };
            music = wildosApp {
              name = "music";
              extraInputs = [ kde.kdbusaddons qt.qtmultimedia pkgs.taglib ];
            };
            videos = wildosApp {
              name = "videos";
              extraInputs = [ kde.kdbusaddons pkgs.mpv ];
            };
            voice = wildosApp {
              name = "voice";
              extraInputs = [ kde.kdbusaddons qt.qtmultimedia pkgs.libopus pkgs.libogg pkgs.libopusenc pkgs.opusfile ];
              # opusenc.h includes <opus.h> and opusfile.h <ogg/ogg.h>, but
              # both keep those in Requires.private, out of our include path.
              nixCflags = "-I${pkgs.libopus.dev}/include/opus -I${pkgs.libogg.dev}/include";
            };
            taskmanager = wildosApp {
              name = "taskmanager";
              extraInputs = [ kde.libksysguard kde.kcoreaddons kde.kservice ];
            };
            pdf = wildosApp {
              name = "pdf";
              extraInputs = [ kde.qtkeychain pkgs.qt6Packages.poppler pkgs.speechd ];
            };
            mail = wildosApp {
              name = "mail";
              extraInputs = [
                kde.qtkeychain
                kde.sonnet
                kde.kstatusnotifieritem
                litehtml-06
                pkgs.gumbo
                eds-356
                pkgs.glib
                pkgs.gpgme
                pkgs.sqlite
              ];
              extraDataDirs = [ eds-356 pkgs.gsettings-desktop-schemas ];
              # EDS 3.56 keeps its schemas in the old gsettings-schemas
              # directory, which no hook adds to XDG_DATA_DIRS for us.
              extraWrapperArgs = [
                "--prefix XDG_DATA_DIRS : ${eds-356}/share/gsettings-schemas/${eds-356.name}"
              ];
            };
          };
        in
        apps // {
          inherit fluent-icons wildos-fonts wildos-ui;
          default = apps.files;
        });

      apps = forAllSystems (system:
        let
          names = [ "files" "notes" "archive" "terminal" "music" "videos" "voice" "taskmanager" "pdf" "mail" ];
        in
        nixpkgs.lib.genAttrs names (name: {
          type = "app";
          program = "${self.packages.${system}.${name}}/bin/wildos-${name}";
        }) // {
          default = self.apps.${system}.files;
        });

      devShells = forAllSystems (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            inputsFrom = builtins.attrValues (removeAttrs self.packages.${system} [ "default" "fluent-icons" "wildos-fonts" ]);
          };
        });
    };
}