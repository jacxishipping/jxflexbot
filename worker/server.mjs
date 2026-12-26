// HTTP API for the Flexbot always-on cloud worker.

import { createServer } from "node:http";
import { StateStore } from "./src/store.mjs";
import { FlexbotWorker } from "./src/worker.mjs";

const PORT = Number(process.env.PORT || 8080);
const MAX_BODY_BYTES = 1024 * 1024;

const store = new StateStore();
const worker = new FlexbotWorker(store);
worker.start();

const server = createServer(async (request, response) => {
  try {
    const url = new URL(request.url || "/", `http://${request.headers.host || "localhost"}`);
    const method = request.method || "GET";

    if (method === "GET" && url.pathname === "/health") {
      return sendJson(response, 200, { ok: true, service: "flexbot-worker" });
    }
    if (method === "GET" && url.pathname === "/") {
      response.writeHead(200, { "Content-Type": "text/plain; charset=utf-8" });
      return response.end("Flexbot worker is running.\n");
    }

    if (method === "POST" && url.pathname === "/v1/pair") {
      const body = await readJson(request);
      const token = typeof body.token === "string" ? body.token.trim() : "";
      if (token.length < 16) {
        return sendJson(response, 400, { ok: false, error: "A pairing token is required." });
      }
      if (!isValidPairPayload(body)) {
        return sendJson(response, 400, { ok: false, error: "Missing Amazon session, filters or warehouses." });
      }
      if (store.isPaired()) {
        const supplied = bearerToken(request);
        if (!store.verifyToken(supplied)) {
          return sendJson(response, 409, { ok: false, error: "This worker is already paired with another Flexbot." });
        }
      }
      const status = worker.pair(token, body);
      return sendJson(response, 200, { ok: true, status });
    }

    if (url.pathname.startsWith("/v1/")) {
      if (!store.isPaired()) {
        return sendJson(response, 401, { ok: false, error: "This worker is not paired yet." });
      }
      const supplied = bearerToken(request);
      if (!store.verifyToken(supplied)) {
        return sendJson(response, 401, { ok: false, error: "Unauthorized" });
      }
    }

    if (method === "GET" && url.pathname === "/v1/status") {
      return sendJson(response, 200, { ok: true, status: worker.status() });
    }

    if ((method === "PUT" || method === "POST") && url.pathname === "/v1/config") {
      const body = await readJson(request);
      worker.applyConfig(body);
      return sendJson(response, 200, { ok: true, status: worker.status() });
    }

    if (method === "POST" && url.pathname === "/v1/pause") {
      return sendJson(response, 200, { ok: true, status: worker.pause() });
    }

    if (method === "POST" && url.pathname === "/v1/resume") {
      return sendJson(response, 200, { ok: true, status: worker.resume() });
    }

    if (method === "POST" && url.pathname === "/v1/snooze") {
      const body = await readJson(request);
      const status = worker.snooze(Number(body.minutes));
      return sendJson(response, 200, { ok: true, status });
    }

    if (method === "GET" && url.pathname === "/v1/activity") {
      const status = worker.status();
      return sendJson(response, 200, {
        ok: true,
        revision: status.activityRevision,
        records: worker.getHistory()
      });
    }

    if (method === "DELETE" && url.pathname === "/v1/activity") {
      return sendJson(response, 200, { ok: true, status: worker.clearActivity() });
    }

    if (method === "DELETE" && url.pathname === "/v1/pair") {
      const status = worker.unpair();
      return sendJson(response, 200, { ok: true, status });
    }

    return sendJson(response, 404, { ok: false, error: "Not found" });
  } catch (error) {
    console.error("Worker request failed:", error);
    if (error?.code === "BODY_TOO_LARGE") {
      return sendJson(response, 413, { ok: false, error: "Request body is too large." });
    }
    if (error?.code === "INVALID_JSON") {
      return sendJson(response, 400, { ok: false, error: "Request body must be valid JSON." });
    }
    return sendJson(response, 500, { ok: false, error: "Worker request failed." });
  }
});

server.listen(PORT, "0.0.0.0", () => {
  console.log(`Flexbot worker listening on port ${PORT}`);
});

for (const signal of ["SIGINT", "SIGTERM"]) {
  process.on(signal, () => {
    worker.stop();
    server.close(() => process.exit(0));
    setTimeout(() => process.exit(0), 2000).unref();
  });
}

function bearerToken(request) {
  const header = request.headers.authorization || "";
  const match = /^Bearer\s+(.+)$/i.exec(header);
  return match ? match[1].trim() : "";
}

function isValidPairPayload(body) {
  const session = body.session;
  if (!session || typeof session !== "object") return false;
  if (typeof session.refreshToken !== "string" || !session.refreshToken) return false;
  if (typeof session.accessToken !== "string" || !session.accessToken) return false;
  if (typeof session.instanceId !== "string" || !session.instanceId) return false;
  if (typeof body.filters !== "object" || body.filters === null) return false;
  if (!Array.isArray(body.warehouses) || body.warehouses.length === 0) return false;
  return true;
}

function sendJson(response, statusCode, payload) {
  const body = JSON.stringify(payload);
  response.writeHead(statusCode, {
    "Content-Type": "application/json; charset=utf-8",
    "Cache-Control": "no-store",
    "Content-Length": Buffer.byteLength(body)
  });
  response.end(body);
}

function readJson(request) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    request.on("data", (chunk) => {
      size += chunk.length;
      if (size > MAX_BODY_BYTES) {
        const error = new Error("Body too large");
        error.code = "BODY_TOO_LARGE";
        reject(error);
        request.destroy();
        return;
      }
      chunks.push(chunk);
    });
    request.on("end", () => {
      if (chunks.length === 0) return resolve({});
      try {
        const parsed = JSON.parse(Buffer.concat(chunks).toString("utf8"));
        resolve(parsed && typeof parsed === "object" ? parsed : {});
      } catch {
        const error = new Error("Invalid JSON");
        error.code = "INVALID_JSON";
        reject(error);
      }
    });
    request.on("error", reject);
  });
}
