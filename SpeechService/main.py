"""Local HTTP bridge for sending text to the NVDA screen reader."""

from __future__ import annotations

import argparse
import sys
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, HTTPServer

import prism


class SpeechHTTPServer(HTTPServer):
    """HTTP server that owns the Prism objects used by its request handler."""

    def __init__(
        self, address: tuple[str, int], context: prism.Context, backend: prism.Backend
    ):
        super().__init__(address, SpeechRequestHandler)
        self.context = context
        self.backend = backend


class SpeechRequestHandler(BaseHTTPRequestHandler):
    """Handle the small, local-only speech API."""

    protocol_version = "HTTP/1.1"

    def do_POST(self) -> None:
        if self.path != "/speak":
            self._send_status(HTTPStatus.NOT_FOUND)
            return

        text = self._read_text_body()
        if text is None:
            return

        if not text:
            self._send_status(
                HTTPStatus.BAD_REQUEST, "Request body must not be empty.\n"
            )
            return

        try:
            self.server.backend.output(text)  # type: ignore[attr-defined]
        except Exception as error:
            self.log_error("Prism failed to output speech: %s", error)
            self._send_status(HTTPStatus.INTERNAL_SERVER_ERROR)
            return

        self._send_status(HTTPStatus.OK)

    def do_GET(self) -> None:
        self._send_method_or_path_error()

    def do_PUT(self) -> None:
        self._send_method_or_path_error()

    def do_DELETE(self) -> None:
        self._send_method_or_path_error()

    def do_PATCH(self) -> None:
        self._send_method_or_path_error()

    def do_HEAD(self) -> None:
        self._send_method_or_path_error()

    def do_OPTIONS(self) -> None:
        self._send_method_or_path_error()

    def send_error(
        self, code: int, message: str | None = None, explain: str | None = None
    ) -> None:
        if code == HTTPStatus.NOT_IMPLEMENTED and self.path == "/speak":
            self._send_status(
                HTTPStatus.METHOD_NOT_ALLOWED, extra_headers={"Allow": "POST"}
            )
            return
        super().send_error(code, message, explain)

    def _send_method_or_path_error(self) -> None:
        if self.path == "/speak":
            self._send_status(
                HTTPStatus.METHOD_NOT_ALLOWED, extra_headers={"Allow": "POST"}
            )
        else:
            self._send_status(HTTPStatus.NOT_FOUND)

    def _read_text_body(self) -> str | None:
        content_length = self.headers.get("Content-Length")
        if content_length is None or not content_length.isdecimal():
            self._send_status(
                HTTPStatus.BAD_REQUEST, "A valid Content-Length header is required.\n"
            )
            return None

        expected_length = int(content_length)
        body = self.rfile.read(expected_length)
        if len(body) != expected_length:
            self._send_status(HTTPStatus.BAD_REQUEST, "Request body was incomplete.\n")
            return None

        try:
            return body.decode("utf-8")
        except UnicodeDecodeError:
            self._send_status(
                HTTPStatus.BAD_REQUEST, "Request body must be valid UTF-8.\n"
            )
            return None

    def _send_status(
        self,
        status: HTTPStatus,
        body: str = "",
        *,
        extra_headers: dict[str, str] | None = None,
    ) -> None:
        encoded_body = body.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(encoded_body)))
        if extra_headers:
            for name, value in extra_headers.items():
                self.send_header(name, value)
        self.end_headers()
        if self.command != "HEAD" and encoded_body:
            self.wfile.write(encoded_body)


def port_number(value: str) -> int:
    try:
        port = int(value)
    except ValueError as error:
        raise argparse.ArgumentTypeError("port must be an integer") from error

    if not 1 <= port <= 65535:
        raise argparse.ArgumentTypeError("port must be between 1 and 65535")
    return port


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description="Local HTTP bridge for NVDA speech output."
    )
    parser.add_argument(
        "--port",
        type=port_number,
        default=8080,
        help="loopback port to listen on (default: 8080)",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    try:
        context = prism.Context()
        backend = context.create(prism.BackendId.NVDA)
    except Exception as error:
        print(f"Unable to initialise the Prism NVDA backend: {error}", file=sys.stderr)
        return 1

    try:
        server = SpeechHTTPServer(("127.0.0.1", args.port), context, backend)
    except OSError as error:
        print(f"Unable to listen on 127.0.0.1:{args.port}: {error}", file=sys.stderr)
        return 1

    print(f"Speech service listening on http://127.0.0.1:{args.port}")
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\nStopping speech service.")
    finally:
        server.server_close()

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
