// Replaces upstream's lib/health-probe.js, which opens a blank window that
// covers the page a person is using over VNC. A context without a page has no
// window, and reading its cookies still needs an answer from the browser.
export function createHealthProbe({ newContext, timeoutMs = 10000 } = {}) {
  async function check() {
    const context = await newContext();
    try {
      await context.cookies();
    } finally {
      context.close().catch(() => {});
    }
  }

  return {
    async probe() {
      let timer;
      const timeout = new Promise((_, reject) => {
        timer = setTimeout(() => reject(new Error("browser did not answer")), timeoutMs);
      });
      const result = check();
      result.catch(() => {}); // it can still fail after the timeout won
      try {
        await Promise.race([result, timeout]);
      } finally {
        clearTimeout(timer);
      }
    },
    async dispose() {},
  };
}
