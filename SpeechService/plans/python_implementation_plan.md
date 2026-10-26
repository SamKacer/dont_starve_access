# Speech Service Implementation Plan

(This plan has been completed)

1. Replace the placeholder `main()` in `main.py` with a standard-library HTTP server. No additional web framework dependency is needed.

2. Add CLI parsing for `--port`, defaulting to `8080`, and reject invalid port values outside `1-65535`.

3. Bind explicitly to `127.0.0.1` rather than all interfaces, so the service is only reachable from the local machine.

4. Initialise Prism once at startup:
   - Create `prism.Context()`.
   - Create an NVDA backend with `context.create(prism.BackendId.NVDA)`.
   - Keep the context and backend alive for the server lifetime.
   - Report startup or backend-initialisation failures clearly and exit with a non-zero status.

5. Implement `POST /speak`:
   - Read the request body using `Content-Length`.
   - Decode the plain-text body as UTF-8.
   - Send the resulting text to `backend.output(text)`.
   - Return `200 OK` with an empty response body when speech is successfully queued or output.

6. Add predictable HTTP error handling:
   - Return `404` for unknown paths.
   - Return `405` for non-POST requests to `/speak`.
   - Return `400` for malformed or missing content length, invalid UTF-8, and empty request bodies.
   - Return `500` when Prism fails to process a request, without terminating the service.

7. Keep requests serialized initially with `http.server.HTTPServer`. This avoids concurrent calls into the single Prism/NVDA backend and suits the lightweight local prototype.

8. Update `README.md` with the concrete behavior: loopback-only binding, UTF-8 request bodies, expected error responses, and an example `curl` or PowerShell request.

9. Manually validate on a Windows machine with NVDA running:
   - Start the server with `uv run python main.py`.
   - Send speech with `curl.exe -X POST --data-binary "Hello" http://127.0.0.1:8080/speak`.
   - Confirm NVDA announces the text.
   - Repeat using a custom port.
   - Confirm `GET /speak`, `POST /unknown`, invalid UTF-8, and an empty body return the expected errors.
   - Confirm the service is not reachable through a non-loopback address.
