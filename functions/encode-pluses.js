// SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
//
// SPDX-License-Identifier: Apache-2.0
//
// Test by downloading https://dl.nerves-project.org/ca-certificates/ca-certificates_20260816+nmu1.tar.xz
function handler(event) {
    var request = event.request;

    if (request.uri.indexOf('+') !== -1) {
        request.uri = request.uri.replace(/\+/g, '%2B');
    }

    return request;
}