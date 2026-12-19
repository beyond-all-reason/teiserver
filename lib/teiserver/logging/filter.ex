defmodule Teiserver.Logging.Filter do
  @moduledoc """
  Some additional logging configuration
  """

  def filter(event, _args) do
    if Map.get(event.meta, :mfa) == {Phoenix.Socket.Transport, :check_origin, 5},
      do: :stop,
      else: :ignore
  end

  # Bandit attaches the full connection and exception to error metadata. Both
  # can contain cookies, credentials, or function arguments holding them.
  def redact_http_error(%{meta: %{domain: domain, crash_reason: {reason, stack}}} = event, _args)
      when domain in [[:bandit], [:elixir, :bandit]] and is_list(stack) do
    error_type = if is_exception(reason), do: reason.__struct__, else: :unknown

    safe_stack =
      Enum.map(stack, fn
        {module, function, args, location} when is_list(args) ->
          {module, function, length(args), location}

        frame ->
          frame
      end)

    message =
      "HTTP request failed (#{inspect(error_type)})\n" <> Exception.format_stacktrace(safe_stack)

    %{event | msg: {:string, message}, meta: Map.drop(event.meta, [:conn, :crash_reason])}
  end

  def redact_http_error(_event, _args), do: :ignore

  @doc """
  add a filter to the loggers so that it doesn't show the very verbose message
  about a connection's host that doesn't match the origin header.
  """
  def silence_bogus_origins do
    :logger.add_primary_filter(:silence_bogus_origins, {&filter/2, []})
  end

  def redact_http_errors do
    :logger.add_primary_filter(:redact_http_errors, {&redact_http_error/2, []})
  end
end
