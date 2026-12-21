// SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
//
// SPDX-License-Identifier: Apache-2.0
//
// Emails ops@, through the alerts topic, when anyone but CI changes a file on dl.
"use strict";

const { SNSClient, PublishCommand } = require("@aws-sdk/client-sns");

const topicArn = process.env.TOPIC_ARN;
const skipRoleIds = new Set((process.env.SKIP_ROLE_IDS || "").split(",").filter(Boolean));
const sns = new SNSClient({ region: topicArn.split(":")[3] });

// "AWS:<role ID>:<session name>" for a role session, "AWS:<user ID>" for an IAM user.
function principal(record) {
  const [id, session] = (record.userIdentity?.principalId || "unknown").replace(/^AWS:/, "").split(":");
  return { id, who: session || id };
}

function size(bytes) {
  if (bytes === undefined) return null;
  const units = ["B", "KB", "MB", "GB", "TB"];
  let n = bytes;
  let u = 0;
  while (n >= 1024 && u < units.length - 1) {
    n /= 1024;
    u++;
  }
  return u === 0 ? `${bytes} B` : `${n.toFixed(1)} ${units[u]} (${bytes} bytes)`;
}

function alert(record) {
  const { who } = principal(record);
  const key = decodeURIComponent(record.s3.object.key.replace(/\+/g, " "));
  const action = record.eventName.startsWith("ObjectRemoved") ? "deleted" : "uploaded";
  const lines = [
    `${who} ${action} a file on dl.nerves-project.org.`,
    "",
    `File:   ${key}`,
    `Size:   ${size(record.s3.object.size) ?? "-"}`,
    `Event:  ${record.eventName}`,
    `When:   ${record.eventTime}`,
    `By:     ${record.userIdentity?.principalId ?? "unknown"}`,
    `From:   ${record.requestParameters?.sourceIPAddress ?? "unknown"}`,
    `URL:    https://dl.nerves-project.org/${key}`,
  ];
  // SNS email subjects: printable ASCII, under 100 characters.
  const subject = `dl: ${who} ${action} ${key}`.replace(/[^\x20-\x7e]/g, "?");
  return {
    Subject: subject.length > 99 ? `${subject.slice(0, 96)}...` : subject,
    Message: lines.join("\n"),
  };
}

exports.handler = async (event) => {
  for (const record of event.Records ?? []) {
    if (skipRoleIds.has(principal(record).id)) continue;
    await sns.send(new PublishCommand({ TopicArn: topicArn, ...alert(record) }));
  }
};
