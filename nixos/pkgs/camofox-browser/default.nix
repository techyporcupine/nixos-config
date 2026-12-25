{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
  makeWrapper,
  nodejs_24,
  libglvnd,
  camoufox,
}:
buildNpmPackage rec {
  pname = "camofox-browser";
  version = "1.19.0";

  src = fetchFromGitHub {
    owner = "jo-inc";
    repo = "camofox-browser";
    rev = "v${version}";
    hash = "sha256-pTfAcYBgXGCvZfxXTduqOHjx3+w0jB/zv3sPs26476E=";
  };

  npmDepsHash = "sha256-cXgDqwO8HgtQsWI5tXFcV1ordbiS/Xeo0ZFzuhFOj68=";
  nodejs = nodejs_24;

  # Install scripts would download a browser
  npmFlags = ["--ignore-scripts"];
  # Upstream's Makefile would download one too
  dontBuild = true;

  nativeBuildInputs = [makeWrapper];

  # Without a fixed window size, Camoufox picks a random one that can be larger
  # than the display. Starting the browser on the first request instead of at
  # boot keeps unused instances small.
  postPatch = ''
    cp ${./health-probe.js} lib/health-probe.js
    substituteInPlace server.js \
      --replace-fail '        humanize: true,
            enable_cache: true,' '        window: process.env.CAMOFOX_WINDOW ? process.env.CAMOFOX_WINDOW.split("x").map(Number) : undefined,
            humanize: true,
            enable_cache: true,' \
      --replace-fail '    const start = Date.now();
        await ensureBrowser();' '    if (process.env.CAMOFOX_PREWARM === "0") return;
        const start = Date.now();
        await ensureBrowser();'
  '';

  installPhase = ''
    runHook preInstall

    npm prune --omit=dev --ignore-scripts --offline
    find node_modules/better-sqlite3/prebuilds -type f ! -name 'linux-*.node' -delete

    app=$out/lib/camofox-browser
    mkdir -p $app/plugins/external-display $app/mcp
    cp -r LICENSE package.json openapi.json server.js lib node_modules $app/
    cp -r plugins/persistence $app/plugins/
    cp -r mcp/lib $app/mcp/ # imported by the persistence plugin
    cp ${./external-display.js} $app/plugins/external-display/index.js
    echo '${builtins.toJSON {
      plugins = {
        persistence.enabled = true;
        external-display.enabled = true;
      };
    }}' > $app/camofox.config.json

    # Firefox loads libEGL at runtime; without it WebGL fails, which looks like a bot
    makeWrapper ${lib.getExe nodejs_24} $out/bin/camofox-browser \
      --add-flags $app/server.js \
      --set-default CAMOUFOX_EXECUTABLE ${lib.getExe camoufox} \
      --prefix LD_LIBRARY_PATH : ${lib.makeLibraryPath [libglvnd]}

    runHook postInstall
  '';

  # The server only logs a plugin that fails to load, then runs without it
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    for plugin in $out/lib/camofox-browser/plugins/*/index.js; do
      ${lib.getExe nodejs_24} --input-type=module -e "await import('$plugin')"
    done
    runHook postInstallCheck
  '';

  meta = {
    description = "REST server that drives the Camoufox anti-detect browser";
    homepage = "https://github.com/jo-inc/camofox-browser";
    license = lib.licenses.mit;
    platforms = ["x86_64-linux" "aarch64-linux"];
    mainProgram = "camofox-browser";
  };
}
