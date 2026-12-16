// SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
//
// SPDX-License-Identifier: Apache-2.0
//
"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const Module = require("node:module");
const path = require("node:path");

const FORWARD_MAP = { "ops@nerves-project.org": ["a@example.com", "b@example.com"] };
process.env.FORWARD_MAP = JSON.stringify(FORWARD_MAP);
process.env.EMAIL_BUCKET = "mail-bucket";
process.env.EMAIL_KEY_PREFIX = "inbound/";

class GetObjectCommand {
  constructor(input) {
    this.input = input;
  }
}

const step = (name) => Object.defineProperty(async (data) => data, "name", { value: name });

const forwarder = {
  parseEvent: step("parseEvent"),
  transformRecipients: step("transformRecipients"),
  fetchMessage: step("fetchMessage"),
  processMessage: step("processMessage"),
  sendMessage: step("sendMessage"),
  calls: [],
  error: null,
  handler(event, context, callback, overrides) {
    forwarder.calls.push({ event, context, overrides });
    setImmediate(() => callback(forwarder.error));
  },
};

// The Lambda runtime provides the AWS SDK; stub it and the vendored forwarder.
const handlerPath = path.join(__dirname, "..", "mail-forwarder", "handler.js");
const load = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === "@aws-sdk/client-s3") return { GetObjectCommand };
  if (request === "./index" && parent?.filename === handlerPath) return forwarder;
  return load.call(this, request, parent, isMain);
};
const { handler } = require(handlerPath);
Module._load = load;

function event(spam = "PASS", virus = "PASS") {
  return {
    Records: [{
      eventSource: "aws:ses",
      eventVersion: "1.0",
      ses: {
        mail: { messageId: "msg-1" },
        receipt: {
          recipients: ["ops@nerves-project.org"],
          spamVerdict: { status: spam },
          virusVerdict: { status: virus },
        },
      },
    }],
  };
}

test.beforeEach((t) => {
  forwarder.calls = [];
  forwarder.error = null;
  t.mock.method(console, "log", () => {});
});

for (const [name, spam, virus] of [["spam", "FAIL", "PASS"], ["virus", "PASS", "FAIL"]]) {
  test(`drops mail with a ${name} FAIL verdict`, async () => {
    assert.equal(await handler(event(spam, virus), {}), undefined);
    assert.equal(forwarder.calls.length, 0);
  });
}

test("forwards clean mail with config from the environment", async () => {
  const context = { awsRequestId: "req-1" };
  await handler(event(), context);

  assert.equal(forwarder.calls.length, 1);
  const { context: ctx, overrides } = forwarder.calls[0];
  assert.equal(ctx, context);
  assert.deepEqual(overrides.config, {
    subjectPrefix: "",
    emailBucket: "mail-bucket",
    emailKeyPrefix: "inbound/",
    allowPlusSign: true,
    forwardMapping: FORWARD_MAP,
  });

  const [parse, transform, fetchStep, processStep, send] = overrides.steps;
  assert.equal(overrides.steps.length, 5);
  assert.equal(parse, forwarder.parseEvent);
  assert.equal(transform, forwarder.transformRecipients);
  assert.notEqual(fetchStep, forwarder.fetchMessage);
  assert.equal(processStep, forwarder.processMessage);
  assert.equal(send, forwarder.sendMessage);
});

test("rejects when the forwarder fails", async () => {
  forwarder.error = new Error("boom");
  await assert.rejects(handler(event(), {}), /boom/);
});

test("fetches the message with a plain S3 read", async () => {
  await handler(event(), {});
  const fetchMessage = forwarder.calls[0].overrides.steps[2];

  const sent = [];
  const data = {
    config: forwarder.calls[0].overrides.config,
    email: { messageId: "msg-1" },
    s3: {
      send: async (command) => {
        sent.push(command);
        return { Body: { transformToString: async () => "raw mail" } };
      },
    },
  };

  assert.equal(await fetchMessage(data), data);
  assert.equal(data.emailData, "raw mail");
  assert.equal(sent.length, 1);
  assert.ok(sent[0] instanceof GetObjectCommand);
  assert.deepEqual(sent[0].input, { Bucket: "mail-bucket", Key: "inbound/msg-1" });
});
