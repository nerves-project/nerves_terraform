// SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
//
// SPDX-License-Identifier: Apache-2.0
//
"use strict";

// Wraps the vendored aws-lambda-ses-forwarder (index.js).

const { GetObjectCommand } = require("@aws-sdk/client-s3");
const forwarder = require("./index");

const forwardMapping = JSON.parse(process.env.FORWARD_MAP);

// Upstream copies the object onto itself first (needs s3:PutObject); a plain read is enough.
async function fetchMessage(data) {
  const key = data.config.emailKeyPrefix + data.email.messageId;
  const result = await data.s3.send(new GetObjectCommand({
    Bucket: data.config.emailBucket,
    Key: key
  }));
  data.emailData = await result.Body.transformToString();
  return data;
}

exports.handler = async function(event, context) {
  const receipt = event.Records?.[0]?.ses?.receipt;
  if (receipt?.spamVerdict?.status === "FAIL" ||
    receipt?.virusVerdict?.status === "FAIL") {
    console.log({
      level: "info",
      message: "Dropping message flagged by SES",
      messageId: event.Records[0].ses.mail.messageId,
      spamVerdict: receipt.spamVerdict?.status,
      virusVerdict: receipt.virusVerdict?.status
    });
    return;
  }

  const config = {
    subjectPrefix: "",
    emailBucket: process.env.EMAIL_BUCKET,
    emailKeyPrefix: process.env.EMAIL_KEY_PREFIX,
    allowPlusSign: true,
    forwardMapping
  };

  const steps = [
    forwarder.parseEvent,
    forwarder.transformRecipients,
    fetchMessage,
    forwarder.processMessage,
    forwarder.sendMessage
  ];

  await new Promise((resolve, reject) => {
    forwarder.handler(event, context, (err) => (err ? reject(err) : resolve()),
      { config, steps });
  });
};
