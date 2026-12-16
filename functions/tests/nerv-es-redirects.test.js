// SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
//
// SPDX-License-Identifier: Apache-2.0
"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

// The real map lives in nerv-es-redirects.tf; tofu test checks it reaches the code. Here a fixture
// stands in, rendered the way templatefile() does with jsonencode().
const template = fs.readFileSync(path.join(__dirname, "..", "nerv-es-redirects.js.tftpl"), "utf8");
const redirects = {
  "/docs": "https://nerves.hexdocs.pm/getting-started.html",
  "/github": "https://github.com/nerves-project/nerves",
  "/fragment": "https://x.test/p?b=2#top",
};

// CloudFront Functions define a global handler instead of exporting one.
const source = template.replace("${redirects}", JSON.stringify(redirects));
const handler = new Function(`${source}\nreturn handler;`)();

const run = (uri, querystring = {}, headers = {}) => handler({ request: { uri, querystring, headers } });
const location = (uri, querystring, headers) => run(uri, querystring, headers).headers.location.value;

test("the template has one placeholder, for the map", () => {
  assert.deepEqual(template.match(/[$%]\{[^}]*\}/g), ["${redirects}"]);
});

for (const [uri, target] of [
  ["/", "https://nerves-project.org/"],
  ["/docs", "https://nerves.hexdocs.pm/getting-started.html"],
  ["/github", "https://github.com/nerves-project/nerves"],
]) {
  test(`${uri} redirects to ${target}`, () => {
    const res = run(uri);
    assert.equal(res.statusCode, 301);
    assert.equal(res.headers.location.value, target);
    assert.equal(res.headers["cache-control"].value, "max-age=3600");
  });
}

test("tolerates trailing slashes", () => {
  assert.equal(location("/docs/"), "https://nerves.hexdocs.pm/getting-started.html");
  assert.equal(location("/github//"), "https://github.com/nerves-project/nerves");
});

test("unknown paths go to the website", () => {
  assert.equal(location("/nope"), "https://nerves-project.org/");
  assert.equal(location("/docs/extra"), "https://nerves-project.org/");
});

test("keeps the query string on a shortlink", () => {
  const qs = {
    q: { value: "a%20b" },
    tag: { value: "x", multiValue: [{ value: "x" }, { value: "y" }] },
    flag: { value: "" },
  };
  assert.equal(location("/docs", qs), "https://nerves.hexdocs.pm/getting-started.html?q=a%20b&tag=x&tag=y&flag");
});

test("drops the query string on the fallback", () => {
  assert.equal(location("/nope", { utm: { value: "x" } }), "https://nerves-project.org/");
});

test("puts the query before a fragment and after an existing one", () => {
  assert.equal(location("/fragment", { a: { value: "1" } }), "https://x.test/p?b=2&a=1#top");
});

test("www.nerv.es answers like the apex", () => {
  const www = { host: { value: "www.nerv.es" } };
  assert.equal(location("/", {}, www), "https://nerves-project.org/");
  assert.equal(location("/docs", {}, www), "https://nerves.hexdocs.pm/getting-started.html");
});
