defmodule TeiserverWeb.Plugs.RealIpPlugTest do
  alias TeiserverWeb.Plugs.RealIpPlug

  use TeiserverWeb.ConnCase, async: true

  test "no header, keep as is", %{conn: conn} do
    remote_ip = conn.remote_ip
    assert RealIpPlug.call(conn, []).remote_ip == remote_ip
  end

  test "IPv4 x-real-ip, replace remote_ip", %{conn: conn} do
    conn = put_req_header(conn, "x-real-ip", "123.123.123.5")
    assert RealIpPlug.call(conn, []).remote_ip == {123, 123, 123, 5}
  end

  test "IPv6 x-real-ip, replace remote_ip", %{conn: conn} do
    conn = put_req_header(conn, "x-real-ip", "2001:db8::1")
    assert RealIpPlug.call(conn, []).remote_ip == {0x2001, 0xDB8, 0, 0, 0, 0, 0, 1}
  end

  test "invalid IP, keep as is", %{conn: conn} do
    remote_ip = conn.remote_ip
    conn = put_req_header(conn, "x-real-ip", "invalid-ip")
    assert RealIpPlug.call(conn, []).remote_ip == remote_ip
  end
end
