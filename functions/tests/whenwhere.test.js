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
const source = fs.readFileSync(path.join(__dirname, "..", "whenwhere.js"), "utf8");
const handler = new Function(`${source}\nreturn handler;`)();

const NOW = "2026-01-02T03:04:05.000Z";

function run(t, { headers = {}, querystring = {} } = {}) {
  t.mock.timers.enable({ apis: ["Date"], now: Date.parse(NOW) });
  return handler({ request: { headers, querystring } });
}

const viewer = {
  "cloudfront-viewer-time-zone": { value: "Europe/Madrid" },
  "cloudfront-viewer-country": { value: "ES" },
  "cloudfront-viewer-city": { value: "L%27Hospitalet" },
};

test("returns time and decoded viewer location as JSON", (t) => {
  const res = run(t, { headers: viewer });

  assert.equal(res.statusCode, 200);
  assert.equal(res.headers["content-type"].value, "application/json");
  assert.equal(res.headers["cache-control"].value, "no-cache, must-revalidate, max-age=0");
  assert.equal(res.headers["x-now"].value, NOW);
  assert.equal(res.headers["x-nonce"], undefined);
  assert.deepEqual(JSON.parse(res.body), {
    now: NOW,
    time_zone: "Europe/Madrid",
    country: "ES",
    city: "L'Hospitalet",
  });
});

test("echoes a valid nonce", (t) => {
  const res = run(t, { querystring: { nonce: { value: "abc123XYZ" } } });

  assert.equal(res.statusCode, 200);
  assert.equal(res.headers["x-nonce"].value, "abc123XYZ");
});

for (const nonce of ["", "a-b", "x".repeat(32)]) {
  test(`rejects nonce ${JSON.stringify(nonce)}`, (t) => {
    const res = run(t, { querystring: { nonce: { value: nonce } } });

    assert.equal(res.statusCode, 400);
    assert.equal(res.body, "Invalid");
  });
}

test("encodes an Erlang term map when asked", (t) => {
  const res = run(t, {
    headers: {
      "content-type": { value: "application/x-erlang-binary" },
      "cloudfront-viewer-country": { value: "ES" },
    },
  });

  const bin = (s) => [109, 0, 0, 0, s.length, ...Buffer.from(s)];
  const expected = Buffer.from([
    131, 116, 0, 0, 0, 2,
    ...bin("now"), ...bin(NOW),
    ...bin("country"), ...bin("ES"),
  ]);

  assert.equal(res.headers["content-type"].value, "application/x-erlang-binary");
  assert.equal(res.body.encoding, "base64");
  assert.deepEqual(Buffer.from(res.body.data, "base64"), expected);
});
