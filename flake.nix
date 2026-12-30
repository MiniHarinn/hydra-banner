{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    rust-overlay = {
      url = "github:oxalica/rust-overlay";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { self, nixpkgs, rust-overlay }:
    let
      systems = [ "x86_64-linux" "aarch64-linux" ];
      forAllSystems = f: nixpkgs.lib.genAttrs systems (system:
        f (import nixpkgs {
          inherit system;
          overlays = [ rust-overlay.overlays.default ];
        }));
      cargoToml = builtins.fromTOML (builtins.readFile ./Cargo.toml);
    in {
      packages = forAllSystems (pkgs:
        let
          toolchain = pkgs.rust-bin.stable.latest.default;
          rustPlatform = pkgs.makeRustPlatform { cargo = toolchain; rustc = toolchain; };
          hydra-banner = rustPlatform.buildRustPackage {
            pname = cargoToml.package.name;
            inherit (cargoToml.package) version;
            src = ./.;
            cargoLock.lockFile = ./Cargo.lock;
            nativeBuildInputs = [ pkgs.pkg-config ];
            buildInputs = [ pkgs.aws-lc ];
          };
        in {
          default = hydra-banner;
          getmd = pkgs.writeShellApplication {
            name = "getmd";
            text = builtins.readFile ./scripts/getmd;
          };
          glb = pkgs.writeShellApplication {
            name = "glb";
            runtimeInputs = [ pkgs.hydra-check pkgs.jq ];
            text = builtins.readFile ./scripts/glb;
          };
          docker = pkgs.dockerTools.buildImage {
            name = "ghcr.io/miniharinn/hydra-banner";
            tag = "latest";
            copyToRoot = [ hydra-banner pkgs.dockerTools.caCertificates ];
            config = {
              Cmd = [ "${hydra-banner}/bin/hydra-banner" ];
              Env = [ "PORT=3000" ];
              ExposedPorts."3000/tcp" = { };
            };
          };
        }
      );

      apps = forAllSystems (pkgs:
        let pkg = name: {
          type = "app";
          program = "${self.packages.${pkgs.stdenv.hostPlatform.system}.${name}}/bin/${name}";
        };
        in {
          getmd = pkg "getmd";
          glb = pkg "glb";
        }
      );

      devShells = forAllSystems (pkgs:
        let
          toolchain = pkgs.rust-bin.stable.latest.default.override {
            extensions = [ "rust-src" "rust-analyzer" "clippy" "rustfmt" ];
          };
        in {
          default = pkgs.mkShell {
            nativeBuildInputs = [ toolchain pkgs.watchexec ];
            RUST_LOG = "hydra_banner=debug,tower_http=debug";
            shellHook = ''echo "dev server: ./scripts/dev"'';
          };
        }
      );
    };
}
