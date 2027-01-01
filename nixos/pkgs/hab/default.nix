{
  lib,
  buildGoModule,
  fetchFromGitHub,
  versionCheckHook,
}:
buildGoModule (finalAttrs: {
  pname = "hab";
  version = "1.11.0";

  src = fetchFromGitHub {
    owner = "balloob";
    repo = "home-assistant-build-cli";
    tag = finalAttrs.version;
    hash = "sha256-1vEqrBxiniwZGflj8vq019vdKBjhBld+Bq2hMmgEHME=";
  };

  # Lets hab reach Home Assistant through oblivigate, and report a refusal at once.
  patches = [./websocket-proxy.patch];

  vendorHash = "sha256-AFV2fNPkUDv5bXaw3NNtqNbYNZiPFkEApawTDjixrOs=";

  ldflags = [
    "-s"
    "-w"
    "-X=main.version=${finalAttrs.version}"
  ];

  subPackages = ["."];

  env.CGO_ENABLED = 0;

  nativeInstallCheckInputs = [versionCheckHook];
  doInstallCheck = true;
  versionCheckProgram = "${placeholder "out"}/bin/hab";
  versionCheckProgramArg = "version";

  meta = {
    description = "CLI utility designed for LLMs to build and manage Home Assistant configurations";
    homepage = "https://github.com/balloob/home-assistant-build-cli";
    changelog = "https://github.com/balloob/home-assistant-build-cli/releases/tag/${finalAttrs.version}";
    license = lib.licenses.asl20;
    mainProgram = "hab";
    platforms = lib.platforms.unix;
  };
})
