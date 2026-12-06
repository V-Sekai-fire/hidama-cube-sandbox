{
  description = "hidama: the Godot cube sandbox's Windows build, exported by the engine release's Windows editor under Proton";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      lib = pkgs.lib;
      proton = import ./nix/proton.nix { inherit pkgs; };

      # The engine release the client is exported with: its Windows editor and template, by hash. No Linux
      # editor: the Windows editor runs under Proton.
      engineRelease = "v0.0.0-20261113200510-2bb0aa62247c";
      engineFile =
        name: sha256:
        pkgs.fetchurl {
          url = "https://github.com/V-Sekai-fire/entities-zone/releases/download/${engineRelease}/${name}";
          inherit sha256;
        };
      # The console wrapper starts the editor named as itself without ".console", so both keep their names.
      editorName = "godot.windows.editor.double.x86_64.llvm";
      editor = engineFile "${editorName}.exe" "8ed6cbebe9f3f7c324abc6af01a9ac978470f65ecd28b6fa05af7a05989846ec";
      editorConsole = engineFile "${editorName}.console.exe" "b44ed11cd2b1b8e051a865347fcbd9cc7ee8243da1721e7245f735a0d2565df4";
      template = engineFile "godot.windows.template_release.double.x86_64.llvm.exe" "c018e4e0362905df92493f3454267619e34eb2a4c3b14ba7522bd986476654da";
      # This release's editor and template link the FoundationDB client through modules/sqlite. The flake
      # engine's builds do not, and this goes when the export moves to them.
      fdbClient = engineFile "fdb_c.dll" "a3c95e5b33357b9bb478ba0632efb02b16cd6b66fb858cfc28941a4af5d8c889";

      # Only what the export reads: the Godot project and the shared host injector.
      source = lib.fileset.toSource {
        root = ./.;
        fileset = lib.fileset.unions [
          ./godot
          ./net/inject-server-host.mjs
        ];
      };

      # The Windows export, with the server host written into the project by the shared injector, which
      # refuses an empty or malformed host. It fails unless the pack holds the cube sandbox and the host.
      mkWindowsExport =
        serverHost:
        pkgs.runCommand "hidama-windows"
          {
            nativeBuildInputs = [ pkgs.nodejs ];
          }
          ''
            ${proton.environment}
            cp -r ${source} work && chmod -R u+w work && cd work
            SERVER_HOST=${lib.escapeShellArg serverHost} node net/inject-server-host.mjs godot/project.godot
            mkdir -p tools out
            cp ${editor} tools/${editorName}.exe
            cp ${editorConsole} tools/${editorName}.console.exe
            cp ${template} tools/template.exe
            cp ${fdbClient} tools/fdb_c.dll
            sed -i "s|^custom_template/release=\"\"|custom_template/release=\"Z:$PWD/tools/template.exe\"|" godot/export_presets.cfg
            grep -q "^custom_template/release=\"Z:$PWD/tools/template.exe\"" godot/export_presets.cfg
            wine=${proton.proton}/bin/wine
            # An error dialog would wait for a click that never comes, so each run has a time limit.
            timeout 600 $wine tools/${editorName}.console.exe --headless --path "Z:$PWD/godot" --import > import.log 2>&1 || true
            timeout 600 $wine tools/${editorName}.console.exe --headless --path "Z:$PWD/godot" --export-release Windows "Z:$PWD/out/hidama.exe" > export.log 2>&1 || true
            cp ${fdbClient} out/fdb_c.dll
            for file in hidama.exe hidama.pck; do
              if [ ! -s "out/$file" ]; then
                tail -n 40 import.log export.log >&2
                echo "error: the Windows export has no $file" >&2
                exit 1
              fi
            done
            grep -aq 'cube_sandbox.gd' out/hidama.pck || { echo "error: the pack has no cube sandbox" >&2; exit 1; }
            grep -aqF ${lib.escapeShellArg serverHost} out/hidama.pck || { echo "error: the pack does not carry the server host" >&2; exit 1; }
            cp -r out "$out"
          '';
    in
    {
      packages.${system} = {
        # The publish: SERVER_HOST=<host> nix build --impure .#windows
        windows = mkWindowsExport (builtins.getEnv "SERVER_HOST");
        proton = proton.proton;
      };

      checks.${system} = {
        # The same export with a stand-in host.
        windows-export = mkWindowsExport "zone.example.org";
      };

      formatter.${system} = pkgs.nixfmt;
    };
}
