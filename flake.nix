{
  description = "Apostrophe - GTK4 Markdown editor (macOS port)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
  };

  outputs = { self, nixpkgs }:
    let
      system = "aarch64-darwin";
      pkgs = import nixpkgs {
        inherit system;
        config = { };
      };

      python = pkgs.python313;
      pythonPkgs = python.pkgs;

      python-with-packages = python.withPackages (ps: with ps; [
        pygobject3
        pycairo
        pypandoc
        chardet
        regex
        pyenchant
        pyobjc-core
        pyobjc-framework-Cocoa
        pyobjc-framework-WebKit
        pyobjc-framework-Quartz
      ]);

      reveal-js = pkgs.fetchFromGitHub {
        owner = "hakimel";
        repo = "reveal.js";
        tag = "5.1.0";
        hash = "sha256-L6KVBw20K67lHT07Ws+ZC2DwdURahqyuyjAaK0kTgN0=";
      };

      # Clean source tree — filters out build artifacts and the dangling config.py symlink
      cleanSrc = pkgs.lib.cleanSourceWith {
        src = pkgs.lib.cleanSource ./.;
        filter = path: type:
          let name = baseNameOf path; in
          name != "builddir" &&
          name != "__pycache__" &&
          name != ".direnv" &&
          !(type == "symlink" && name == "config.py");
      };

    in {

      # ── Dev shell (unchanged) ───────────────────────────────────────────

      devShells.${system}.default = pkgs.mkShell {
        name = "apostrophe-dev";

        nativeBuildInputs = with pkgs; [
          meson
          ninja
          pkg-config
          desktop-file-utils
          gobject-introspection
          wrapGAppsHook4
          gettext
          glib  # for glib-compile-schemas
        ];

        buildInputs = with pkgs; [
          gtk4
          libadwaita
          gtksourceview5
          libspelling
          glib
          pango
          cairo
          gdk-pixbuf
          shared-mime-info
          pandoc
        ];

        packages = with pkgs; [
          # Python with all needed packages
          (python.withPackages (ps: with ps; [
            pygobject3
            pycairo
            pypandoc
            chardet
            regex
            pyenchant
            pyobjc-core
            pyobjc-framework-Cocoa
            pyobjc-framework-WebKit
            pyobjc-framework-Quartz
          ]))
          pandoc
        ];

        shellHook = ''
          # Set up GI typelib paths so Python can find GTK4, Adw, etc.
          export GI_TYPELIB_PATH="${pkgs.lib.makeSearchPath "lib/girepository-1.0" [
            pkgs.gtk4
            pkgs.libadwaita
            pkgs.gtksourceview5
            pkgs.libspelling
            pkgs.glib
            pkgs.pango
            pkgs.gdk-pixbuf
            pkgs.gobject-introspection
          ]}''${GI_TYPELIB_PATH:+:$GI_TYPELIB_PATH}"

          # Set up XDG_DATA_DIRS for GSettings schemas, icons, etc.
          export XDG_DATA_DIRS="${pkgs.lib.makeSearchPath "share" [
            pkgs.gtk4
            pkgs.libadwaita
            pkgs.gsettings-desktop-schemas
            pkgs.shared-mime-info
            pkgs.hicolor-icon-theme
            pkgs.adwaita-icon-theme
          ]}''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}"

          # GSettings schemas
          export GSETTINGS_SCHEMA_DIR="$PWD/builddir/data:${pkgs.lib.makeSearchPath "share/glib-2.0/schemas" [
            pkgs.gsettings-desktop-schemas
            pkgs.gtk4
          ]}''${GSETTINGS_SCHEMA_DIR:+:$GSETTINGS_SCHEMA_DIR}"

          # Make reveal.js available
          export REVEALJS_PATH="${reveal-js}"

          # Library paths for dynamic linking
          export DYLD_LIBRARY_PATH="${pkgs.lib.makeLibraryPath [
            pkgs.gtk4
            pkgs.libadwaita
            pkgs.gtksourceview5
            pkgs.libspelling
            pkgs.glib
            pkgs.pango
            pkgs.cairo
            pkgs.gdk-pixbuf
          ]}''${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}"

          echo "Apostrophe dev shell ready!"
          echo "  Build: meson setup builddir --prefix=$PWD/install -Dprofile=development && ninja -C builddir"
          echo "  Run:   ./builddir/local-apostrophe"
        '';
      };

      # ── Packages ──────────────────────────────────────────────────────────

      packages.${system} = {

        # Installable package
        default = pkgs.stdenv.mkDerivation {
          pname = "apostrophe";
          version = "3.4";

          src = cleanSrc;

          nativeBuildInputs = with pkgs; [
            meson
            ninja
            pkg-config
            wrapGAppsHook4
            gettext
            glib
            desktop-file-utils
            gobject-introspection
          ];

          buildInputs = with pkgs; [
            gtk4
            libadwaita
            gtksourceview5
            libspelling
            glib
            pango
            cairo
            gdk-pixbuf
            shared-mime-info
            gsettings-desktop-schemas
            hicolor-icon-theme
            adwaita-icon-theme
            python-with-packages
            pandoc
          ];

          mesonFlags = [
            "-Dprofile=default"
          ];

          # Upstream meson.build is missing conf.set() calls for several
          # config.py.in variables — patch them in.
          postPatch = ''
            substituteInPlace meson.build \
              --replace-fail "conf.set('LOCAL_BUILD', 'False')" "conf.set('LOCAL_BUILD', 'False')
            conf.set('NAME_SUFFIX', name_suffix)
            conf.set('GETTEXT_PACKAGE', gettext_package)
            conf.set('LOCALEDIR', localedir)"

            # GTK4 renames the icon cache tool; fix the post-install script
            substituteInPlace build-aux/meson_post_install.py \
              --replace-fail "gtk-update-icon-cache" "gtk4-update-icon-cache"
          '';

          preFixup = ''
            # Fix shebang to use our Python (with PyGObject, PyObjC, etc.)
            substituteInPlace "$out/bin/apostrophe" \
              --replace-fail "#!/usr/bin/env python3" "#!${python-with-packages}/bin/python3"

            gappsWrapperArgs+=(
              --set REVEALJS_PATH "${reveal-js}"
              --prefix PYTHONPATH : "$out/${python.sitePackages}"
              --prefix DYLD_LIBRARY_PATH : "${pkgs.lib.makeLibraryPath [
                pkgs.gtk4
                pkgs.libadwaita
                pkgs.gtksourceview5
                pkgs.libspelling
                pkgs.glib
                pkgs.pango
                pkgs.cairo
                pkgs.gdk-pixbuf
              ]}"
              --prefix PATH : "${pkgs.pandoc}/bin"
            )
          '';

          meta = {
            description = "GTK4 Markdown editor (macOS port)";
            license = pkgs.lib.licenses.gpl3Plus;
            platforms = [ "aarch64-darwin" ];
            mainProgram = "apostrophe";
          };
        };

        # macOS .app bundle
        app = let
          apostrophe = self.packages.${system}.default;
        in pkgs.stdenv.mkDerivation {
          pname = "apostrophe-app";
          version = "3.4";

          dontUnpack = true;

          nativeBuildInputs = [ pkgs.librsvg ];

          buildPhase = ''
            # Convert SVG icon to macOS .icns via iconset
            mkdir -p icons.iconset
            for size in 16 32 128 256 512; do
              rsvg-convert -w $size -h $size \
                ${./data/icons/org.gnome.gitlab.somas.Apostrophe.svg} \
                -o icons.iconset/icon_''${size}x''${size}.png
              double=$((size * 2))
              rsvg-convert -w $double -h $double \
                ${./data/icons/org.gnome.gitlab.somas.Apostrophe.svg} \
                -o icons.iconset/icon_''${size}x''${size}@2x.png
            done
            /usr/bin/iconutil -c icns icons.iconset -o apostrophe.icns
          '';

          installPhase = ''
            mkdir -p "$out/Applications/Apostrophe.app/Contents/MacOS"
            mkdir -p "$out/Applications/Apostrophe.app/Contents/Resources"

            cp apostrophe.icns "$out/Applications/Apostrophe.app/Contents/Resources/"

            cat > "$out/Applications/Apostrophe.app/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key>
  <string>Apostrophe</string>
  <key>CFBundleDisplayName</key>
  <string>Apostrophe</string>
  <key>CFBundleIdentifier</key>
  <string>org.gnome.gitlab.somas.Apostrophe</string>
  <key>CFBundleVersion</key>
  <string>3.4</string>
  <key>CFBundleShortVersionString</key>
  <string>3.4</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleExecutable</key>
  <string>Apostrophe</string>
  <key>CFBundleIconFile</key>
  <string>apostrophe</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key>
      <string>Markdown Document</string>
      <key>CFBundleTypeRole</key>
      <string>Editor</string>
      <key>LSItemContentTypes</key>
      <array>
        <string>net.daringfireball.markdown</string>
        <string>public.plain-text</string>
      </array>
      <key>CFBundleTypeExtensions</key>
      <array>
        <string>md</string>
        <string>markdown</string>
        <string>mdown</string>
        <string>mkd</string>
        <string>txt</string>
      </array>
    </dict>
  </array>
</dict>
</plist>
PLIST

            cat > "$out/Applications/Apostrophe.app/Contents/MacOS/Apostrophe" << 'LAUNCHER'
#!/bin/bash
exec "${apostrophe}/bin/apostrophe" "$@"
LAUNCHER
            chmod +x "$out/Applications/Apostrophe.app/Contents/MacOS/Apostrophe"
          '';

          meta = {
            description = "Apostrophe macOS app bundle";
            license = pkgs.lib.licenses.gpl3Plus;
            platforms = [ "aarch64-darwin" ];
          };
        };
      };

      # ── nix run support ─────────────────────────────────────────────────

      apps.${system}.default = {
        type = "app";
        program = "${self.packages.${system}.default}/bin/apostrophe";
      };
    };
}
