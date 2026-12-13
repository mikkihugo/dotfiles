export const SharedAgentBoard = async () => {
  const running = new Set();

  const post = (phase) => {
    Bun.spawn([process.env.HOME + "/.local/bin/agent-board-job-event", "opencode", phase], {
      stdin: "ignore",
      stdout: "ignore",
      stderr: "ignore",
    }).unref();
  };

  return {
    "chat.message": async ({ sessionID }) => {
      if (!running.has(sessionID)) {
        running.add(sessionID);
        post("started");
      }
    },
    event: async ({ event }) => {
      if (event.type === "session.idle" && running.delete(event.properties.sessionID)) {
        post("finished");
      }
    },
  };
};
