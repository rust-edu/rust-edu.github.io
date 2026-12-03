#!/usr/bin/env python3
"""Serve one trial image on loopback. Its two compressed layers come from Actions storage on demand."""
import hashlib
import io
import json
import os
import shutil
import subprocess
import sys
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path


def digest(data):
    return "sha256:" + hashlib.sha256(data).hexdigest()


def pack(layout, output):
    manifest = json.loads((layout / "manifest.json").read_bytes())
    assert len(manifest["layers"]) == 2
    metadata = output / "metadata"
    metadata.mkdir(parents=True)
    shutil.copyfile(layout / "manifest.json", metadata / "manifest.json")
    shutil.copyfile(layout / manifest["config"]["digest"].removeprefix("sha256:"), metadata / "config.json")
    for index, layer in enumerate(manifest["layers"]):
        assert layer["mediaType"].endswith("gzip")
        destination = output / f"layer{index}"
        destination.mkdir()
        shutil.copyfile(layout / layer["digest"].removeprefix("sha256:"), destination / "blob")


def serve(arch, port_file):
    repository = os.environ["GITHUB_REPOSITORY"]
    run = os.environ["GITHUB_RUN_ID"]
    api = f"repos/{repository}/actions"
    artifacts = json.loads(subprocess.check_output(["gh", "api", f"{api}/runs/{run}/artifacts?per_page=100"]))
    by_name = {item["name"]: item["id"] for item in artifacts["artifacts"] if not item["expired"]}

    def archive(name):
        artifact = by_name[f"probe-{arch}-{name}"]
        data = subprocess.check_output(["gh", "api", f"{api}/artifacts/{artifact}/zip"], timeout=45)
        return zipfile.ZipFile(io.BytesIO(data))

    with archive("metadata") as metadata:
        raw_manifest = metadata.read("manifest.json")
        config = metadata.read("config.json")
    manifest = json.loads(raw_manifest)
    descriptors = {item["digest"]: (index, item["size"]) for index, item in enumerate(manifest["layers"])}

    class Registry(BaseHTTPRequestHandler):
        def do_HEAD(self):
            self.send_resource(False)

        def do_GET(self):
            self.send_resource(True)

        def send_resource(self, send_body):
            reference = self.path.rsplit("/", 1)[-1]
            kind = "application/octet-stream"
            if self.path == "/v2/":
                data, kind = b"{}", "application/json"
            elif self.path in ("/v2/edu/manifests/probe", f"/v2/edu/manifests/{digest(raw_manifest)}"):
                data, kind = raw_manifest, manifest["mediaType"]
            elif self.path == f"/v2/edu/blobs/{digest(config)}":
                data = config
            elif self.path.startswith("/v2/edu/blobs/") and reference in descriptors:
                index, size = descriptors[reference]
                data = None
                if send_body:
                    with archive(f"layer{index}") as transfer:
                        data = transfer.read("blob")
                    if len(data) != size or digest(data) != reference:
                        self.send_error(502, "artifact did not match the OCI descriptor")
                        return
            else:
                self.send_error(404)
                return
            self.send_response(200)
            self.send_header("Docker-Distribution-Api-Version", "registry/2.0")
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(size if data is None else len(data)))
            if self.path != "/v2/":
                self.send_header("Docker-Content-Digest", reference if data is None else digest(data))
            self.end_headers()
            if send_body:
                self.wfile.write(data)

    server = ThreadingHTTPServer(("127.0.0.1", 0), Registry)
    port_file.write_text(f"localhost:{server.server_port}/edu@{digest(raw_manifest)}\n")
    server.serve_forever()


if sys.argv[1] == "pack":
    pack(Path(sys.argv[2]), Path(sys.argv[3]))
elif sys.argv[1] == "serve":
    serve(sys.argv[2], Path(sys.argv[3]))
else:
    raise SystemExit("expected pack or serve")
