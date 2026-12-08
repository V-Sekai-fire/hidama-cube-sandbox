{
  description = "hidama: the cube sandbox page and the Godot cube sandbox's Windows build (exported by the engine release's Windows editor under Proton), and their push to itch.io";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs { inherit system; };
      lib = pkgs.lib;
      proton = import ./nix/proton.nix { inherit pkgs; };

      # The engine release the client is exported with: entities-godot's own flake (dev/flake-engine) builds
      # the Windows editor and template, double precision, Vulkan, with modules/http3 (WebTransportPeer and
      # HTTP3Client over picoquic). By hash. No Linux editor: the Windows editor runs under Proton. Its
      # builds link no FoundationDB, so the export ships no fdb_c.dll.
      engineRelease = "v0.0.0-20261208040009-1437b1cd6e5a";
      engineFile =
        name: sha256:
        pkgs.fetchurl {
          url = "https://github.com/V-Sekai-fire/entities-godot/releases/download/${engineRelease}/${name}";
          inherit sha256;
        };
      # The console wrapper starts the editor named as itself without ".console", so both keep their names.
      editorName = "godot.windows.editor.double.x86_64";
      editor = engineFile "${editorName}.exe" "sha256-WmGOB5oOYKRc5OoG+l/8pHuLMVdDQu5dWv0xvUEMrUg=";
      editorConsole = engineFile "${editorName}.console.exe" "sha256-oXVxxSoR8Jyrxu90FJFqWck+oLS5J9xIchqSdcDe+RI=";
      template = engineFile "godot.windows.template_release.double.x86_64.exe" "sha256-NpbJjgPMprJNtDEEHR5ZG1ZfF5LIE5qUbyjlWoNg4bg=";
      templateConsole = engineFile "godot.windows.template_release.double.x86_64.console.exe" "sha256-tFVW93E7Apwl9JkX4hnA3OD2cWF3tl4zrE+j422drkA=";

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
            sed -i "s|^custom_template/release=\"\"|custom_template/release=\"Z:$PWD/tools/template.exe\"|" godot/export_presets.cfg
            grep -q "^custom_template/release=\"Z:$PWD/tools/template.exe\"" godot/export_presets.cfg
            wine=${proton.proton}/bin/wine
            # An error dialog would wait for a click that never comes, so each run has a time limit.
            timeout 600 $wine tools/${editorName}.console.exe --headless --path "Z:$PWD/godot" --import > import.log 2>&1 || true
            timeout 600 $wine tools/${editorName}.console.exe --headless --path "Z:$PWD/godot" --export-release Windows "Z:$PWD/out/hidama.exe" > export.log 2>&1 || true
            # The console wrapper beside the game prints its output to a terminal (hidama.console.exe).
            cp ${templateConsole} out/hidama.console.exe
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
      # The page as Pages serves it: the tracked tree less .github and the paths .gitattributes marks
      # export-ignore (the Godot project and this flake), the same tree `git archive` gives.
      exportIgnored =
        let
          lines = lib.splitString "\n" (builtins.readFile ./.gitattributes);
          matches = map (builtins.match "^/([^ ]+) export-ignore$") lines;
        in
        [ ".github" ] ++ map builtins.head (builtins.filter (m: m != null) matches);
      page = lib.cleanSourceWith {
        src = self;
        filter =
          path: _type:
          !(lib.any (ignored: lib.hasPrefix "${toString self}/${ignored}" (toString path)) exportIgnored);
      };
      mkHtml =
        serverHost:
        pkgs.runCommand "hidama-html" { nativeBuildInputs = [ pkgs.nodejs ]; } ''
          cp -r ${page} "$out" && chmod -R u+w "$out"
          SERVER_HOST=${lib.escapeShellArg serverHost} node "$out/net/inject-server-host.mjs" "$out/index.html"
          grep -qF ${lib.escapeShellArg serverHost} "$out/index.html" || { echo "error: index.html does not carry the server host" >&2; exit 1; }
        '';

      # Push the Windows build to ifiregames/hidama with butler from nixpkgs, as this commit's short hash.
      # SERVER_HOST=<host> BUTLER_API_KEY=<key> nix run --impure .#itch
      mkItchPush =
        serverHost:
        let
          windows = mkWindowsExport serverHost;
          version = self.shortRev or "dirty";
        in
        pkgs.writeShellApplication {
          name = "hidama-itch-push";
          runtimeInputs = [ pkgs.butler ];
          text = ''
            if [ -z "''${BUTLER_API_KEY:-}" ]; then
              echo "error: set BUTLER_API_KEY (an itch.io API key that can push to ifiregames/hidama)" >&2
              exit 1
            fi
            butler push ${windows} ifiregames/hidama:windows --userversion ${version}
          '';
        };
    in
    {
      packages.${system} = {
        # SERVER_HOST=<host> nix build --impure .#html
        html = mkHtml (builtins.getEnv "SERVER_HOST");
        # The publish: SERVER_HOST=<host> nix build --impure .#windows
        windows = mkWindowsExport (builtins.getEnv "SERVER_HOST");
        proton = proton.proton;
        itch = mkItchPush (builtins.getEnv "SERVER_HOST");
      };

      apps.${system}.itch = {
        type = "app";
        program = lib.getExe self.packages.${system}.itch;
      };

      checks.${system} = {
        # The same export with a stand-in host.
        windows-export = mkWindowsExport "zone.example.org";
        html = mkHtml "zone.example.org";
      };

      formatter.${system} = pkgs.nixfmt;
    };
}
