// Draws the browser on the X display named by DISPLAY instead of starting Xvfb,
// so a VNC server on that display stays connected when the browser restarts.
export function register(app, ctx) {
  const display = process.env.DISPLAY;
  if (!display) throw new Error("external-display plugin needs DISPLAY");
  ctx.plugin.registerVirtualDisplayProvider(() => ({
    get: async () => display,
    kill() {},
  }));
}
