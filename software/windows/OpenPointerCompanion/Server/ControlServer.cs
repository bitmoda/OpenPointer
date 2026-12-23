using System.Net.WebSockets;
using System.Text;
using OpenPointerCompanion.Input;
using OpenPointerCompanion.Protocol;

namespace OpenPointerCompanion.Server;

internal sealed class ControlServer
{
    private readonly AppSettings _settings;
    private readonly WinMouseController _mouse = new();
    private readonly WinKeyboardController _keyboard = new();
    private readonly WinFocusTracker _focus = new();
    private readonly WinAudioController _audio = new();
    private readonly object _gate = new();
    private readonly SemaphoreSlim _sendLock = new(1, 1);
    private WebApplication? _app;
    private WebSocket? _activeSocket;
    private string _activeClientId = "";
    private readonly HashSet<string> _revokedClientIds = new(StringComparer.Ordinal);
    private const string RescanMessage = "Another phone connected by scanning the pairing code. Scan the code to connect again.";

    public event Action<string?>? ClientChanged;
    public event Action<string>? Failed;

    public ControlServer(AppSettings settings)
    {
        _settings = settings;
        _focus.Changed += items => SendToClient(CommandParser.FocusTargets(items));
        _focus.Start();
    }

    public async Task StartAsync()
    {
        await StopAsync();

        var builder = WebApplication.CreateSlimBuilder();
        builder.WebHost.UseUrls($"http://0.0.0.0:{_settings.Port}");
        builder.Logging.ClearProviders();

        var app = builder.Build();
        app.UseWebSockets(new WebSocketOptions
        {
            KeepAliveInterval = TimeSpan.FromSeconds(15)
        });

        app.MapGet("/", () => Results.Text("OpenPointer Companion"));
        app.Map("/ws", HandleSocket);

        _app = app;
        try
        {
            await app.StartAsync();
        }
        catch (Exception ex)
        {
            Failed?.Invoke(ex.Message);
            throw;
        }
    }

    public async Task StopAsync()
    {
        DisconnectClient();
        if (_app != null)
        {
            await _app.StopAsync();
            await _app.DisposeAsync();
            _app = null;
        }
    }

    public void DisconnectClient(bool notifyingPhone = false)
    {
        WebSocket? socket;
        lock (_gate)
        {
            socket = _activeSocket;
            _activeSocket = null;
            _activeClientId = "";
        }

        if (socket != null)
        {
            if (notifyingPhone)
            {
                _ = CloseAfterNotice(socket);
            }
            else
            {
                try
                {
                    socket.Abort();
                }
                catch
                {
                    // Already closed.
                }
            }
        }

        ReleaseSessionInput();
        ClientChanged?.Invoke(null);
    }

    private async Task CloseAfterNotice(WebSocket socket)
    {
        try
        {
            if (socket.State == WebSocketState.Open)
            {
                await SendAsync(socket, CommandParser.Disconnect(), CancellationToken.None);
                await socket.CloseAsync(WebSocketCloseStatus.NormalClosure, "disconnect", CancellationToken.None);
                return;
            }
        }
        catch
        {
            // Fall through and abort if the notice could not be sent.
        }

        try
        {
            socket.Abort();
        }
        catch
        {
            // Already closed.
        }
    }

    private void ReleaseSessionInput()
    {
        _mouse.ReleaseButtons();
        _mouse.CancelTapAnchor();
        _audio.RestoreIfNeeded();
        WinLens.Set(false);
    }

    private async Task HandleSocket(HttpContext context)
    {
        if (!context.WebSockets.IsWebSocketRequest)
        {
            context.Response.StatusCode = StatusCodes.Status400BadRequest;
            await context.Response.WriteAsync("WebSocket required");
            return;
        }

        using var socket = await context.WebSockets.AcceptWebSocketAsync();
        using var authLimit = CancellationTokenSource.CreateLinkedTokenSource(context.RequestAborted);
        authLimit.CancelAfter(TimeSpan.FromSeconds(8));
        var authenticated = false;
        var buffer = new byte[16 * 1024];

        try
        {
            while (socket.State == WebSocketState.Open)
            {
                using var message = new MemoryStream();
                WebSocketReceiveResult result;
                var readToken = authenticated ? context.RequestAborted : authLimit.Token;
                do
                {
                    result = await socket.ReceiveAsync(buffer, readToken);
                    if (result.MessageType == WebSocketMessageType.Close)
                    {
                        return;
                    }
                    message.Write(buffer, 0, result.Count);
                    if (message.Length > 4 * 1024 * 1024)
                    {
                        await socket.CloseAsync(WebSocketCloseStatus.MessageTooBig, "too large", context.RequestAborted);
                        return;
                    }
                } while (!result.EndOfMessage);

                if (result.MessageType != WebSocketMessageType.Text)
                {
                    continue;
                }

                var command = CommandParser.Parse(message.ToArray());
                if (command is null)
                {
                    continue;
                }

                switch (command)
                {
                    case HelloCommand hello:
                        if (!string.IsNullOrWhiteSpace(hello.ComputerId) &&
                            !string.Equals(hello.ComputerId, _settings.ComputerId, StringComparison.OrdinalIgnoreCase))
                        {
                            await SendAsync(socket, CommandParser.Error("wrong_computer", "This pairing is for a different computer."), context.RequestAborted);
                            await socket.CloseAsync(WebSocketCloseStatus.PolicyViolation, "wrong_computer", context.RequestAborted);
                            return;
                        }
                        if (string.Equals(hello.Auth, _settings.Pin, StringComparison.Ordinal))
                        {
                            var name = string.IsNullOrWhiteSpace(hello.Name) ? "iPhone" : hello.Name;
                            WebSocket? previous = null;
                            var busy = false;
                            var revoked = false;
                            lock (_gate)
                            {
                                var sameClient = !string.IsNullOrEmpty(hello.ClientId) &&
                                    string.Equals(hello.ClientId, _activeClientId, StringComparison.Ordinal);
                                if (!string.IsNullOrEmpty(hello.ClientId) && _revokedClientIds.Contains(hello.ClientId) && !hello.Pair)
                                {
                                    revoked = true;
                                }
                                else if (_activeSocket != null && !ReferenceEquals(_activeSocket, socket) && !sameClient && !hello.Pair)
                                {
                                    busy = true;
                                }
                                else
                                {
                                    previous = ReferenceEquals(_activeSocket, socket) ? null : _activeSocket;
                                    var previousId = previous != null ? _activeClientId : "";
                                    _activeSocket = socket;
                                    _activeClientId = hello.ClientId;
                                    if (!string.IsNullOrEmpty(hello.ClientId))
                                    {
                                        _revokedClientIds.Remove(hello.ClientId);
                                    }
                                    if (hello.Pair && previous != null && !string.IsNullOrEmpty(previousId) &&
                                        !string.Equals(previousId, hello.ClientId, StringComparison.Ordinal))
                                    {
                                        _revokedClientIds.Add(previousId);
                                    }
                                }
                            }
                            if (revoked)
                            {
                                await SendAsync(socket, CommandParser.Error("rescan", RescanMessage), context.RequestAborted);
                                await socket.CloseAsync(WebSocketCloseStatus.PolicyViolation, "rescan", context.RequestAborted);
                                return;
                            }
                            if (busy)
                            {
                                await SendAsync(socket, CommandParser.Error("busy", "This computer is already connected to another phone."), context.RequestAborted);
                                await socket.CloseAsync(WebSocketCloseStatus.PolicyViolation, "busy", context.RequestAborted);
                                return;
                            }
                            authenticated = true;
                            if (previous != null)
                            {
                                ReleaseSessionInput();
                                if (hello.Pair)
                                {
                                    try
                                    {
                                        await SendAsync(previous, CommandParser.Error("rescan", RescanMessage), CancellationToken.None);
                                    }
                                    catch
                                    {
                                        // The previous phone may already be gone.
                                    }
                                }
                                try
                                {
                                    previous.Abort();
                                }
                                catch
                                {
                                    // Already closed.
                                }
                            }
                            await SendAsync(socket, CommandParser.HelloAck(_settings.ComputerId, _settings.ComputerName), context.RequestAborted);
                            if (hello.ResetFocus)
                            {
                                _focus.Reset();
                            }
                            await SendAsync(socket, CommandParser.FocusTargets(_focus.Snapshots()), context.RequestAborted);
                            ClientChanged?.Invoke(name);
                        }
                        else
                        {
                            await SendAsync(socket, CommandParser.Error("unauthorized", "Invalid pairing code"), context.RequestAborted);
                            await socket.CloseAsync(WebSocketCloseStatus.PolicyViolation, "unauthorized", context.RequestAborted);
                            return;
                        }
                        break;
                    case PingCommand:
                        await SendAsync(socket, CommandParser.Pong(), context.RequestAborted);
                        break;
                    default:
                        if (authenticated)
                        {
                            var active = false;
                            lock (_gate)
                            {
                                active = ReferenceEquals(_activeSocket, socket);
                            }
                            if (active)
                            {
                                Dispatch(command);
                            }
                        }
                        break;
                }
            }
        }
        catch (OperationCanceledException)
        {
            // Shutdown or client gone.
        }
        catch (WebSocketException)
        {
            // Client dropped.
        }
        finally
        {
            var endedSession = false;
            lock (_gate)
            {
                if (ReferenceEquals(_activeSocket, socket))
                {
                    _activeSocket = null;
                    _activeClientId = "";
                    endedSession = true;
                }
            }
            if (endedSession)
            {
                ReleaseSessionInput();
                ClientChanged?.Invoke(null);
            }
        }
    }

    private void Dispatch(Command command)
    {
        switch (command)
        {
            case MouseMoveCommand move:
                _mouse.Move(move.Dx, move.Dy);
                break;
            case MouseClickCommand click:
                _mouse.Click(click.Button, click.Count);
                break;
            case TapAnchorCommand:
                _mouse.NoteTapAnchor();
                break;
            case TapRestoreCommand:
                _mouse.RestoreTapAnchor();
                break;
            case TapCancelCommand:
                _mouse.CancelTapAnchor();
                break;
            case MouseDownCommand down:
                _mouse.Down(down.Button);
                break;
            case MouseUpCommand up:
                _mouse.Up(up.Button);
                break;
            case ScrollCommand scroll:
                _mouse.Scroll(scroll.Dx, scroll.Dy);
                break;
            case TextCommand text:
                _keyboard.Type(text.Text, replace: text.Mode.Equals("replace", StringComparison.OrdinalIgnoreCase));
                break;
            case KeyCommand key:
                _keyboard.Press(key.Key, key.Modifiers);
                break;
            case UndoInsertCommand:
                _keyboard.UndoInsert();
                break;
            case ImageCommand image when image.Data.Length > 0:
                _keyboard.PasteImage(image.Data);
                break;
            case FocusTargetCommand focus:
                _focus.Activate(focus.Id);
                break;
            case MuteCommand mute:
                _audio.SetSessionMuted(mute.On);
                break;
            case ZoomCommand zoom:
                WinLens.Set(zoom.On, zoom.Amount);
                break;
            case SearchCommand:
                _keyboard.OpenSearch();
                break;
        }
    }

    public void SendToClient(string text)
    {
        WebSocket? socket;
        lock (_gate)
        {
            socket = _activeSocket;
        }
        if (socket is not { State: WebSocketState.Open })
        {
            return;
        }
        _ = SendAsync(socket, text, CancellationToken.None);
    }

    private async Task SendAsync(WebSocket socket, string text, CancellationToken token)
    {
        var bytes = Encoding.UTF8.GetBytes(text);
        await _sendLock.WaitAsync(token);
        try
        {
            if (socket.State == WebSocketState.Open)
            {
                await socket.SendAsync(bytes, WebSocketMessageType.Text, true, token);
            }
        }
        catch (WebSocketException)
        {
            // Client dropped mid-send.
        }
        finally
        {
            _sendLock.Release();
        }
    }
}
