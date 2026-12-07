/**
 * Optional Cloudflare Worker WebSocket Proxy for Gemini Live API.
 *
 * Deploy this Worker with your secret `GEMINI_API_KEY` environment variable
 * (`wrangler secret put GEMINI_API_KEY`) and paste the Worker's `wss://...` URL
 * into Mantra Jap Counter's Gemini Live settings so mass users can use
 * Gemini Live AI without entering their own API key or exposing yours in GitHub.
 */

const GEMINI_LIVE_UPSTREAM =
  'https://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent';

export default {
  async fetch(request, env) {
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') {
      return new Response('Mantra Jap Counter Gemini Live WebSocket Proxy OK', {
        status: 200,
      });
    }

    if (!env.GEMINI_API_KEY) {
      return new Response('Missing GEMINI_API_KEY secret', { status: 500 });
    }

    const upstreamUrl = `${GEMINI_LIVE_UPSTREAM}?key=${encodeURIComponent(
      env.GEMINI_API_KEY,
    )}`;

    const upstreamResp = await fetch(upstreamUrl, {
      headers: { Upgrade: 'websocket' },
    });

    const upstreamSocket = upstreamResp.webSocket;
    if (!upstreamSocket) {
      return new Response('Failed to upgrade upstream WebSocket', {
        status: 502,
      });
    }
    upstreamSocket.accept();

    const pair = new WebSocketPair();
    const [clientSocket, serverSocket] = Object.values(pair);
    serverSocket.accept();

    serverSocket.addEventListener('message', (event) => {
      try {
        upstreamSocket.send(event.data);
      } catch (_) {}
    });

    upstreamSocket.addEventListener('message', (event) => {
      try {
        serverSocket.send(event.data);
      } catch (_) {}
    });

    const closeBoth = (code, reason) => {
      try {
        serverSocket.close(code, reason);
      } catch (_) {}
      try {
        upstreamSocket.close(code, reason);
      } catch (_) {}
    };

    serverSocket.addEventListener('close', (e) => closeBoth(e.code, e.reason));
    upstreamSocket.addEventListener('close', (e) => closeBoth(e.code, e.reason));

    return new Response(null, { status: 101, webSocket: clientSocket });
  },
};
