// The Cloudflare entry point. Only this file knows about the runtime: `cloudflare:email` is
// imported when a mail is sent, so every module also loads under plain node.

import { handleEmail, handleReport } from "./intake.js";
import { deliverPending } from "./notify.js";

const dependencies = (env) => ({
  now: () => Date.now(),
  sendEmail: async ({ from, to, raw }) => {
    const { EmailMessage } = await import("cloudflare:email");
    await env.MAIL.send(new EmailMessage(from, to, raw));
  },
  fetch: (url, init) => fetch(url, init),
});

export default {
  fetch: (request, env, ctx) => handleReport(request, env, ctx, dependencies(env)),
  scheduled: (controller, env) => deliverPending(env, dependencies(env)),
  email: (message, env, ctx) => handleEmail(message, env, ctx, dependencies(env)),
};
