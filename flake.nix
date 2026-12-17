{
  description = "YLang — a small compiled programming language";

  inputs.nixpkgs.url = "https://channels.nixos.org/nixpkgs-unstable/nixexprs.tar.zst";

  outputs = { self, nixpkgs }:
    let
      systems = [ "x86_64-linux" ];
      forAllSystems = nixpkgs.lib.genAttrs systems;
      pkgsFor = system: import nixpkgs { inherit system; };

      mkYLang = pkgs: pkgs.stdenv.mkDerivation {
        pname = "ylang";
        version = pkgs.lib.trim (builtins.readFile ./VERSION);
        src = self;

        nativeBuildInputs = with pkgs; [
          gnumake
          python3
          makeWrapper
          gcc
          clang
          pkg-config
          binutils
          rustc # Compile the optional Rust extern "C" ABI integration fixture.
        ];

        buildInputs = with pkgs; [
          curl
        ];

        dontConfigure = true;

        buildPhase = ''
          runHook preBuild
          make CC=${pkgs.stdenv.cc}/bin/cc PREFIX="$out"
          runHook postBuild
        '';

        doCheck = true;
        checkPhase = ''
          runHook preCheck
          make CC=${pkgs.stdenv.cc}/bin/cc PREFIX="$out" test
          runHook postCheck
        '';

        installPhase = ''
          runHook preInstall

          make CC=${pkgs.stdenv.cc}/bin/cc PREFIX="$out" install

          install -d "$out/share/ylang" "$out/include/ylang" "$out/share/doc/ylang"
          # make install already places top-level modules here. Copy the rest
          # of the source tree into the same directory without nesting stdlib/.
          cp -R stdlib/. "$out/share/ylang/stdlib/"
          cp -R include/ylang/. "$out/include/ylang/"
          install -m 0644 README.md CHANGELOG.md LICENSE "$out/share/doc/ylang/"
          version="$(tr -d '\r\n' < VERSION)"
          for doc in "docs/CHANGELOG-$version.md" "docs/ROADMAP-$version.md" \
                     docs/language-spec.md docs/NIX.md docs/WINDOWS.md docs/GUI-API-SPEC.md; do
            if [ -f "$doc" ]; then
              install -m 0644 "$doc" "$out/share/doc/ylang/"
            fi
          done

          wrapProgram "$out/bin/ylang" \
            --prefix PATH : "${pkgs.lib.makeBinPath [
              pkgs.gcc
              pkgs.clang
              pkgs.binutils
              pkgs.pkg-config
            ]}" \
            --prefix PKG_CONFIG_PATH : "${pkgs.curl.dev}/lib/pkgconfig" \
            --prefix LD_LIBRARY_PATH : "${pkgs.curl}/lib"

          # Verify std.* resolution against the installed package path, not
          # the source checkout or YLANG_PATH.
          cat > "$TMPDIR/std-import-smoke.yl" <<'EOF'
from std.math import sqrt as root;
fn int main() {
    print(root(25.0));
    return 0;
}
EOF
          env -u YLANG_PATH "$out/bin/ylang" build \
            "$TMPDIR/std-import-smoke.yl" -o "$TMPDIR/std-import-smoke"
          test "$("$TMPDIR/std-import-smoke")" = "5"

          runHook postInstall
        '';

        meta = {
          description = "A small compiled language with readable syntax and explicit types";
          homepage = "https://github.com/Yassine-Jemi01/ylang";
          license = pkgs.lib.licenses.mit;
          platforms = [ "x86_64-linux" ];
          mainProgram = "ylang";
        };
      };
    in
    {
      packages = forAllSystems (system:
        let
          pkgs = pkgsFor system;
          ylang = mkYLang pkgs;
        in {
          default = ylang;
          ylang = ylang;
        });

      apps = forAllSystems (system: {
        default = {
          type = "app";
          program = "${self.packages.${system}.default}/bin/ylang";
        };
      });

      devShells = forAllSystems (system:
        let pkgs = pkgsFor system;
        in {
          default = pkgs.mkShell {
            packages = with pkgs; [
              gcc
              clang
              gnumake
              python3
              pkg-config
              curl
              SDL2
              SDL2_mixer
              binutils
              rustc
            ];

            shellHook = ''
              export YLANG_PATH="$PWD/stdlib"
              printf 'YLang development environment ready. Run: make test\n'
            '';
          };
        });
    };
}
