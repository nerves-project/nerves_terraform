// SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
//
// SPDX-License-Identifier: Apache-2.0
//
"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");
const path = require("node:path");

process.env.TOPIC_ARN = "arn:aws:sns:us-east-1:123456789012:nerves-alerts";
process.env.SKIP_ROLE_IDS = "AROACIROLE";

const sent = [];
let region;

class SNSClient {
  constructor(config) {
    region = config.region;
  }

  async send(command) {
    sent.push(command.input);
  }
}

class PublishCommand {
  constructor(input) {
    this.input = input;
  }
}

// The Lambda runtime provides the AWS SDK; stub it.
const load = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === "@aws-sdk/client-sns") return { SNSClient, PublishCommand };
  return load.call(this, request, parent, isMain);
};
const { handler } = require(path.join(__dirname, "..", "dl-alerts", "index.js"));
Module._load = load;

function record(eventName, principalId, key, size) {
  return {
    eventName,
    eventTime: "2026-12-21T10:00:00.000Z",
    userIdentity: { principalId },
    requestParameters: { sourceIPAddress: "192.0.2.1" },
    s3: { object: { key, size } },
  };
}

test.beforeEach(() => {
  sent.length = 0;
});

test("publishes to the topic's region", () => {
  assert.equal(region, "us-east-1");
});

test("alerts on a person's upload with who, file and size", async () => {
  await handler({ Records: [record("ObjectCreated:Put", "AWS:AROASSO:gworkman", "tools/my+file%2B1.tar.gz", 5 * 1024 * 1024)] });

  assert.equal(sent.length, 1);
  assert.equal(sent[0].TopicArn, process.env.TOPIC_ARN);
  assert.equal(sent[0].Subject, "dl: gworkman uploaded tools/my file+1.tar.gz");
  assert.match(sent[0].Message, /^gworkman uploaded a file on dl\.nerves-project\.org\./);
  assert.match(sent[0].Message, /File: +tools\/my file\+1\.tar\.gz/);
  assert.match(sent[0].Message, /Size: +5\.0 MB \(5242880 bytes\)/);
  assert.match(sent[0].Message, /By: +AWS:AROASSO:gworkman/);
});

test("alerts on deletes, which carry no size", async () => {
  await handler({ Records: [record("ObjectRemoved:DeleteMarkerCreated", "AWS:AROASSO:gworkman", "tools/old.tar.gz")] });

  assert.equal(sent[0].Subject, "dl: gworkman deleted tools/old.tar.gz");
  assert.match(sent[0].Message, /Size: +-/);
  assert.match(sent[0].Message, /Event: +ObjectRemoved:DeleteMarkerCreated/);
});

test("skips CI's role, whatever its session name", async () => {
  await handler({
    Records: [
      record("ObjectCreated:Put", "AWS:AROACIROLE:GitHubActions", "a.tar.gz", 1),
      record("ObjectCreated:Put", "AWS:AROACIROLE:other", "b.tar.gz", 1),
    ],
  });

  assert.equal(sent.length, 0);
});

test("alerts on a session named like CI's but from another role", async () => {
  await handler({ Records: [record("ObjectCreated:Put", "AWS:AROAOTHER:GitHubActions", "a.tar.gz", 1)] });

  assert.equal(sent.length, 1);
});

test("alerts on IAM users and unknown principals", async () => {
  await handler({
    Records: [
      record("ObjectCreated:Put", "AWS:AIDAUSER", "a.tar.gz", 1),
      record("ObjectCreated:Put", undefined, "b.tar.gz", 1),
    ],
  });

  assert.equal(sent.length, 2);
  assert.equal(sent[0].Subject, "dl: AIDAUSER uploaded a.tar.gz");
  assert.equal(sent[1].Subject, "dl: unknown uploaded b.tar.gz");
});

test("keeps the subject short and ASCII", async () => {
  await handler({ Records: [record("ObjectCreated:Put", "AWS:AROASSO:gworkman", `${"x".repeat(150)}%C3%A9`, 1)] });

  assert.ok(sent[0].Subject.length <= 99);
  assert.match(sent[0].Subject, /^[\x20-\x7e]+$/);
});
