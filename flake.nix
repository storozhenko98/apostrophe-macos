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

      reveal-js = pkgs.fetchFromGitHub {
        owner = "hakimel";
        repo = "reveal.js";
        tag = "5.1.0";
        hash = "sha256-L6KVBw20K67lHT07Ws+ZC2DwdURahqyuyjAaK0kTgN0=";
      };

    in {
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
    };
}
