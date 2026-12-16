// SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
//
// SPDX-License-Identifier: Apache-2.0
//
"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

// CloudFront Functions define a global handler instead of exporting one.
const source = fs.readFileSync(path.join(__dirname, "..", "encode-pluses.js"), "utf8");
const handler = new Function(`${source}\nreturn handler;`)();

const run = (uri) => handler({ request: { uri, headers: {} } });

test("encodes every raw + in the URI", () => {
  assert.equal(
    run("/ca-certificates/ca-certificates_20260816+nmu1+b2.tar.xz").uri,
    "/ca-certificates/ca-certificates_20260816%2Bnmu1%2Bb2.tar.xz"
  );
});

test("leaves other characters untouched", () => {
  const uri = "/a b/%2B/%20/~x-y_z.tar.gz";
  assert.equal(run(uri).uri, uri);
});

test("returns the request it was given", () => {
  const request = { uri: "/a+b", headers: { host: { value: "dl.nerves-project.org" } } };
  assert.equal(handler({ request }), request);
});
