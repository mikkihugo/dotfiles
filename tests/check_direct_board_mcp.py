"""Verify participant auth against a disposable, loopback-only MCP fixture."""

import argparse
import json
import os
from urllib.error import HTTPError
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, ProxyHandler, Request, build_opener


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class Client:
    def __init__(self, url, token):
        self.url = url
        self.headers = {
            "Authorization": f"Bearer {token}",
            "Accept": "application/json, text/event-stream",
            "Content-Type": "application/json",
        }
        self.opener = build_opener(ProxyHandler({}), NoRedirect())
        self.message_id = 0

    def request(self, method, params=None, *, notification=False):
        message = {"jsonrpc": "2.0", "method": method}
        if params is not None:
            message["params"] = params
        if not notification:
            self.message_id += 1
            message["id"] = self.message_id
        request = Request(self.url, json.dumps(message).encode(), self.headers)
        with self.opener.open(request, timeout=5) as response:
            session = response.headers.get("Mcp-Session-Id")
            if session:
                self.headers["Mcp-Session-Id"] = session
            if response.headers.get_content_type() == "text/event-stream":
                for line in response:
                    if line.startswith(b"data:") and line[5:].strip():
                        return json.loads(line[5:])
                raise RuntimeError("no MCP response in event stream")
            body = response.read()
            return json.loads(body) if body else {}

    def initialize(self):
        reply = self.request("initialize", {
            "protocolVersion": "2025-03-26",
            "capabilities": {},
            "clientInfo": {"name": "dotfiles-cutover-check", "version": "1"},
        })
        self.headers["MCP-Protocol-Version"] = reply["result"]["protocolVersion"]
        self.request("notifications/initialized", notification=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("url")
    parser.add_argument("--read-tool", required=True, help="known no-argument read-only tool")
    args = parser.parse_args()
    parsed = urlsplit(args.url)
    if (parsed.scheme != "http" or parsed.hostname not in {"127.0.0.1", "::1"}
            or parsed.username or parsed.password or parsed.path != "/mcp"
            or parsed.query or parsed.fragment):
        parser.error("use the disposable loopback HTTP /mcp endpoint")
    token = os.environ.get("TEST_BOARD_PARTICIPANT_TOKEN")
    if not token:
        parser.error("TEST_BOARD_PARTICIPANT_TOKEN must contain a synthetic fixture credential")

    try:
        Client(args.url, token + "-invalid").initialize()
    except HTTPError as exc:
        if exc.code not in {401, 403}:
            raise
    else:
        raise SystemExit("FAIL: invalid participant credential accepted")

    client = Client(args.url, token)
    client.initialize()
    tools = client.request("tools/list", {})["result"]["tools"]
    if args.read_tool not in {tool["name"] for tool in tools}:
        raise SystemExit("FAIL: required read tool missing")
    reply = client.request("tools/call", {"name": args.read_tool, "arguments": {}})
    if "error" in reply:
        raise SystemExit(f"FAIL: direct tool rejected: {reply['error']['message']}")
    if "result" not in reply or reply["result"].get("isError"):
        raise SystemExit("FAIL: direct tool did not succeed")
    print("PASS: credential gate, initialize, discovery and metadata-free read")


if __name__ == "__main__":
    main()
