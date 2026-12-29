# SPDX-FileCopyrightText: 2026 BEAMOps Software Consultancy Limited
#
# SPDX-License-Identifier: Apache-2.0
#
# Read-only checks of the live services. Run: elixir smoke/smoke_test.exs
# The DNS checks compare against OpenTofu outputs read from $TOFU_OUTPUTS (default
# outputs.json), and the mail checks need AWS credentials. Both skip without them.
# SMOKE_MODE=deploy (right after an apply) only warns on slow async state: SES DKIM
# verification and DNSSEC at the registry. The default, drift, fails on it.
# With $TLS_EXPIRY_REPORT set, certificates expiring soon are listed in that file.

ExUnit.start(trace: true, seed: 0, timeout: 120_000)
if report = System.get_env("TLS_EXPIRY_REPORT"), do: File.write!(report, "")
{:ok, _} = Application.ensure_all_started([:inets, :ssl])

defmodule Smoke do
  require Record

  @resolver {{1, 1, 1, 1}, 53}

  Record.defrecordp(
    :cert,
    :OTPCertificate,
    Record.extract(:OTPCertificate, from_lib: "public_key/include/public_key.hrl")
  )

  Record.defrecordp(
    :tbs,
    :OTPTBSCertificate,
    Record.extract(:OTPTBSCertificate, from_lib: "public_key/include/public_key.hrl")
  )

  def ssl_opts do
    [
      verify: :verify_peer,
      cacerts: :public_key.cacerts_get(),
      customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
    ]
  end

  def http(method, url, headers \\ []) do
    ssl = ssl_opts()

    headers = for {k, v} <- headers, do: {~c"#{k}", ~c"#{v}"}
    opts = [timeout: 15_000, connect_timeout: 10_000, autoredirect: false, ssl: ssl]

    {:ok, {{_, status, _}, resp_headers, body}} =
      :httpc.request(method, {~c"#{url}", headers}, opts, body_format: :binary)

    {status, Map.new(resp_headers, fn {k, v} -> {to_string(k), to_string(v)} end), body}
  end

  # The leaf's expiry, after full verification that lets only an expired certificate through.
  def cert_expiry(host) do
    verify_fun = fn
      _, {:bad_cert, :cert_expired}, state -> {:valid, state}
      _, {:bad_cert, _} = reason, _ -> {:fail, reason}
      _, {:extension, _}, state -> {:unknown, state}
      _, _valid, state -> {:valid, state}
    end

    opts = [server_name_indication: ~c"#{host}", verify_fun: {verify_fun, nil}] ++ ssl_opts()
    {:ok, socket} = :ssl.connect(~c"#{host}", 443, opts, 10_000)
    {:ok, der} = :ssl.peercert(socket)
    :ssl.close(socket)

    cert(tbsCertificate: tbs(validity: {:Validity, _, not_after})) =
      :public_key.pkix_decode_cert(der, :otp)

    asn1_time(not_after)
  end

  defp asn1_time({:utcTime, t}), do: asn1_time({:generalTime, ~c"20" ++ t})

  defp asn1_time({:generalTime, t}) do
    <<y::binary-4, mo::binary-2, d::binary-2, h::binary-2, mi::binary-2, s::binary-2, "Z">> =
      to_string(t)

    [y, mo, d, h, mi, s] = Enum.map([y, mo, d, h, mi, s], &String.to_integer/1)
    DateTime.new!(Date.new!(y, mo, d), Time.new!(h, mi, s))
  end

  def lookup(name, type) do
    :inet_res.lookup(~c"#{name}", :in, type, nameservers: [@resolver], timeout: 5_000)
  end

  # Runs fun up to 3 times, 20 s apart, logging each failed attempt.
  def retry(fun, attempt \\ 1) do
    fun.()
  rescue
    e ->
      if attempt == 3, do: reraise(e, __STACKTRACE__)
      reason = e |> Exception.message() |> String.trim()
      IO.puts("\n    attempt #{attempt} failed, retrying in 20 s: #{reason}")
      Process.sleep(20_000)
      retry(fun, attempt + 1)
  end

  # Slow async state: a warning in deploy mode, a failure otherwise.
  def eventually(what, fun) do
    fun.()
  rescue
    e in ExUnit.AssertionError ->
      if System.get_env("SMOKE_MODE") != "deploy", do: reraise(e, __STACKTRACE__)
      warn("#{what} not settled yet, the weekly drift run fails on it: #{Exception.message(e)}")
  end

  def warn(message) do
    message = String.replace(message, "\n", " ")
    if System.get_env("GITHUB_ACTIONS"), do: IO.puts("::warning::#{message}")
    IO.puts("\n    warning: #{message}")
  end

  def ip(host) do
    [ip | _] = lookup(host, :a)
    ip
  end

  # Asks our own Route 53 servers, not a caching resolver, so a just-applied record shows.
  def route53_lookup(name_servers, name, type) do
    ns = name_servers |> names() |> hd()
    opts = [nameservers: [{ip(ns), 53}], recurse: false, timeout: 5_000]
    :inet_res.lookup(~c"#{name}", :in, type, opts)
  end

  def parent_servers(zone) do
    [_, parent] = String.split(zone, ".", parts: 2)
    names(lookup(parent, :ns))
  end

  # NS records for zone from each of its parent zone's servers, asked without recursion.
  def delegation(zone) do
    each_parent(zone, fn server ->
      opts = [nameservers: [{ip(server), 53}], recurse: false, timeout: 5_000]

      with {:ok, msg} <- :inet_res.resolve(~c"#{zone}", :in, :ns, opts) do
        ns =
          for rr <- :inet_dns.msg(msg, :anlist) ++ :inet_dns.msg(msg, :nslist),
              :inet_dns.rr(rr, :type) == :ns,
              do: :inet_dns.rr(rr, :data)

        {:ok, names(ns)}
      end
    end)
  end

  # Asks each of zone's parent servers. A server that times out 3 times is skipped
  # with a warning, so one flaky registry server does not fail the run. A wrong answer
  # or any other error still fails.
  def each_parent(zone, fun) do
    for server <- parent_servers(zone),
        answer = ask(zone, server, fun),
        answer != :unreachable,
        into: %{},
        do: {server, answer}
  end

  defp ask(zone, server, fun, attempt \\ 1) do
    case fun.(server) do
      {:ok, answer} ->
        answer

      {:error, :timeout} when attempt < 3 ->
        Process.sleep(5_000)
        ask(zone, server, fun, attempt + 1)

      {:error, :timeout} ->
        warn("#{server} did not answer for #{zone} after 3 tries, skipped")
        :unreachable
    end
  end

  def names(list), do: list |> Enum.map(&(&1 |> to_string() |> normalize())) |> Enum.sort()

  def normalize(name), do: name |> String.downcase() |> String.trim_trailing(".")

  # "<key tag> <algorithm> <digest type> <digest>", digest upcased and unsplit.
  def ds(record) do
    [tag, alg, type | digest] = String.split(record)
    Enum.join([tag, alg, type, digest |> Enum.join() |> String.upcase()], " ")
  end

  # Values by name, without sensitive ones. `tofu output -json` wraps each value
  # with its type; dflook's json_output_path has the bare values.
  def outputs(path) do
    if File.exists?(path) do
      for {name, out} <- JSON.decode!(File.read!(path)),
          not match?(%{"sensitive" => true}, out),
          into: %{},
          do: {name, with(%{"value" => v, "type" => _} <- out, do: v)}
    end
  end

  # DS records for zone from each of its parent zone's servers, asked without recursion.
  def parent_ds(zone) do
    each_parent(zone, fn server ->
      args = [
        "@#{:inet.ntoa(ip(server))}",
        "+time=5",
        "+tries=2",
        "+norecurse",
        "+short",
        zone,
        "DS"
      ]

      # dig exits 9 when the server did not answer.
      case System.cmd("dig", args) do
        {out, 0} -> {:ok, out |> String.split("\n", trim: true) |> Enum.map(&ds/1)}
        {_, 9} -> {:error, :timeout}
      end
    end)
  end

  def dig(server \\ "1.1.1.1", args) do
    {out, 0} = System.cmd("dig", ["@#{server}", "+time=5", "+tries=2" | args])
    out
  end

  def aws(args) do
    args = args ++ ["--region", "us-east-1", "--output", "text"]
    System.cmd("aws", args, stderr_to_stdout: true)
  end

  def forwarder_errors do
    aws([
      "logs",
      "filter-log-events",
      "--log-group-name=/aws/lambda/nerves-mail-forwarder",
      "--start-time=#{System.os_time(:millisecond) - 24 * 3600 * 1000}",
      ~s(--filter-pattern=?ERROR ?"Task timed out" ?"level: 'error'"),
      "--query=length(events)"
    ])
  end

  # The CLI paginates and applies --query per page, so it prints one count per page.
  def error_count(out), do: out |> String.split() |> Enum.map(&String.to_integer/1) |> Enum.sum()

  # A @tag skip value: false to run, else the reason, printed up front.
  def skip_unless(true, _reason), do: false

  def skip_unless(false, reason) do
    IO.puts("Skipping: #{reason}")
    reason
  end

  # A @tag skip value per output name.
  def output_skips(nil, path, names) do
    reason = skip_unless(false, "DNS checks, no OpenTofu outputs at #{path}")
    Map.new(names, &{&1, reason})
  end

  def output_skips(outputs, path, names) do
    Map.new(names, &{&1, skip_unless(Map.has_key?(outputs, &1), "#{&1} not in #{path}")})
  end

  def aws? do
    System.find_executable("aws") != nil and match?({_, 0}, aws(["sts", "get-caller-identity"]))
  end
end

defmodule SmokeTest do
  use ExUnit.Case, async: true
  import Smoke

  @dl_object "/ca-certificates/ca-certificates_20260816+nmu1.tar.xz"

  @zones ~w(nerves-project.org nerv.es)

  @tls_hosts ~w(nerves-project.org www.nerves-project.org dl.nerves-project.org
                whenwhere.nerves-project.org compatibility.nerves-project.org
                precompiled.nerv.es nerv.es www.nerv.es)

  @tls_min_days 21

  @redirects %{
    "https://www.nerves-project.org/" => "https://nerves-project.org/",
    "https://nerv.es/" => "https://nerves-project.org/",
    "http://nerv.es/docs" => "https://nerv.es/docs",
    "https://www.nerv.es/" => "https://nerves-project.org/",
    "https://nerv.es/docs" => "https://nerves.hexdocs.pm/getting-started.html",
    "https://nerv.es/docs/" => "https://nerves.hexdocs.pm/getting-started.html",
    "https://www.nerv.es/github" => "https://github.com/nerves-project/nerves",
    "https://nerv.es/github" => "https://github.com/nerves-project/nerves",
    "https://nerv.es/no-such-shortlink" => "https://nerves-project.org/"
  }

  @no_aws Smoke.skip_unless(Smoke.aws?(), "mail checks, no AWS credentials")

  @outputs_path System.get_env("TOFU_OUTPUTS", "outputs.json")
  @outputs Smoke.outputs(@outputs_path)
  @skip_output Smoke.output_skips(
                 @outputs,
                 @outputs_path,
                 ~w(route53_name_servers dnssec_ds_records ses_dkim_records)
               )

  test "dl over HTTPS" do
    retry(fn ->
      assert {200, _, _} = http(:head, "https://dl.nerves-project.org" <> @dl_object)
    end)
  end

  test "dl over plain HTTP, for old Buildroot configs" do
    retry(fn ->
      assert {200, _, _} = http(:head, "http://dl.nerves-project.org" <> @dl_object)
    end)
  end

  test "whenwhere returns JSON with the nonce" do
    retry(fn ->
      {status, headers, body} = http(:get, "https://whenwhere.nerves-project.org/?nonce=smoke")
      assert status == 200
      assert headers["content-type"] == "application/json"
      assert headers["x-nonce"] == "smoke"
      assert headers["cache-control"] =~ "no-cache"
      assert %{"now" => now} = JSON.decode!(body)
      assert {:ok, _, _} = DateTime.from_iso8601(now)
    end)
  end

  test "whenwhere returns an Erlang term" do
    retry(fn ->
      {status, headers, body} =
        http(:get, "https://whenwhere.nerves-project.org/", [
          {"content-type", "application/x-erlang-binary"}
        ])

      assert status == 200
      assert headers["content-type"] == "application/x-erlang-binary"
      assert %{"now" => _} = :erlang.binary_to_term(body, [:safe])
    end)
  end

  test "nerves-project.org" do
    retry(fn -> assert {200, _, _} = http(:get, "https://nerves-project.org/") end)
  end

  for host <- @tls_hosts do
    test "#{host} TLS certificate is valid for more than #{@tls_min_days} days" do
      not_after = retry(fn -> cert_expiry(unquote(host)) end)
      days = DateTime.diff(not_after, DateTime.utc_now(), :day)

      message =
        "#{unquote(host)}: certificate expires in #{days} days (#{DateTime.to_date(not_after)})"

      report = System.get_env("TLS_EXPIRY_REPORT")
      if report && days <= @tls_min_days, do: File.write!(report, message <> "\n", [:append])
      assert days > @tls_min_days, message
    end
  end

  for {from, to} <- @redirects do
    test "#{from} redirects to #{to}" do
      retry(fn ->
        {status, headers, _} = http(:head, unquote(from))
        assert status in 301..308
        assert headers["location"] == unquote(to)
      end)
    end
  end

  for zone <- @zones do
    @tag skip: @skip_output["route53_name_servers"]
    test "#{zone} delegation at the parent and 1.1.1.1 is route53_name_servers" do
      want = names(@outputs["route53_name_servers"][unquote(zone)])
      got = delegation(unquote(zone))
      assert map_size(got) > 0, "no #{unquote(zone)} parent server answered"
      assert got == Map.new(got, fn {server, _} -> {server, want} end)
      assert names(lookup(unquote(zone), :ns)) == want
    end

    # Every parent server, asked directly, so no resolver cache is involved.
    @tag skip: @skip_output["dnssec_ds_records"]
    test "#{zone} DS at the parent is dnssec_ds_records" do
      want = ds(@outputs["dnssec_ds_records"][unquote(zone)])

      eventually("#{unquote(zone)} DS at the registry", fn ->
        got = parent_ds(unquote(zone))
        assert map_size(got) > 0, "no #{unquote(zone)} parent server answered"
        assert Enum.reject(got, fn {_, ds} -> want in ds end) == []
      end)
    end

    ds? = dig(["+short", zone, "DS"]) != ""
    @tag skip: skip_unless(ds?, "#{zone} DNSSEC, no DS at the parent yet")
    test "#{zone} validates with DNSSEC" do
      eventually("#{unquote(zone)} DNSSEC validation", fn ->
        assert dig(["+dnssec", unquote(zone), "SOA"]) =~ ~r/^;; flags:[^;]* ad[ ;]/m
      end)
    end
  end

  @tag skip: @skip_output["ses_dkim_records"] || @skip_output["route53_name_servers"]
  test "SES DKIM CNAMEs at Route 53 are ses_dkim_records" do
    ns = @outputs["route53_name_servers"]["nerves-project.org"]
    want = for r <- @outputs["ses_dkim_records"], do: r |> String.split() |> List.delete_at(1)

    got =
      for [name, _] <- want,
          do: [name, route53_lookup(ns, name, :cname) |> names() |> Enum.join(" ")]

    assert got == want
  end

  @tag skip: @skip_output["route53_name_servers"]
  test "nerves-project.org MX at Route 53 is SES" do
    ns = @outputs["route53_name_servers"]["nerves-project.org"]

    assert route53_lookup(ns, "nerves-project.org", :mx) == [
             {10, ~c"inbound-smtp.us-east-1.amazonaws.com"}
           ]
  end

  @tag skip: @no_aws
  test "SES identity nerves-project.org can send, with DKIM verified" do
    {out, status} =
      aws(~w(sesv2 get-email-identity --email-identity nerves-project.org
            --query [VerifiedForSendingStatus,DkimAttributes.Status]))

    assert status == 0, out
    eventually("SES DKIM verification", fn -> assert String.split(out) == ~w(True SUCCESS) end)
  end

  # The plan role cannot read logs, so the drift run skips this check.
  @forwarder_errors if !@no_aws, do: forwarder_errors()
  @no_logs @no_aws ||
             skip_unless(
               not (elem(@forwarder_errors, 0) =~ "AccessDenied"),
               "forwarder logs, the role lacks logs:FilterLogEvents"
             )

  @tag skip: @no_logs
  test "mail forwarder logged no errors in the last 24 h" do
    {out, status} = @forwarder_errors
    assert status == 0, out
    count = Smoke.error_count(out)
    assert count == 0, "#{count} forwarder errors in the last 24 h"
  end
end
