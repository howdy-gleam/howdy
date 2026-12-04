-module(howdy_inertia_test_ffi).
-export([ws_open/2, ws_send/2, ws_recv/1, ws_close/1, crashes/1]).

%% A bare WebSocket client for testing the live socket: no library reacting
%% to frames, so a test sees exactly what the server sent.

ws_open(Port, Path) ->
    {ok, S} = gen_tcp:connect("127.0.0.1", Port, [binary, {active, false}], 2000),
    ok = gen_tcp:send(S, [<<"GET ">>, Path, <<" HTTP/1.1\r\nHost: 127.0.0.1:">>,
                          integer_to_binary(Port),
                          <<"\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                            "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\n"
                            "Sec-WebSocket-Version: 13\r\n\r\n">>]),
    ok = read_handshake(S, <<>>),
    S.

read_handshake(S, Acc) ->
    {ok, Byte} = gen_tcp:recv(S, 1, 2000),
    Data = <<Acc/binary, Byte/binary>>,
    case binary:longest_common_suffix([Data, <<"\r\n\r\n">>]) of
        4 ->
            <<"HTTP/1.1 101", _/binary>> = Data,
            ok;
        _ -> read_handshake(S, Data)
    end.

%% Send a masked text frame, as a browser must.
ws_send(S, Text) ->
    Mask = crypto:strong_rand_bytes(4),
    Len = byte_size(Text),
    Header = if
        Len < 126 -> <<1:1, 0:3, 1:4, 1:1, Len:7>>;
        true -> <<1:1, 0:3, 1:4, 1:1, 126:7, Len:16>>
    end,
    ok = gen_tcp:send(S, [Header, Mask, mask(Text, Mask)]),
    nil.

mask(Data, <<A, B, C, D>>) ->
    Key = [A, B, C, D],
    {Masked, _} = lists:mapfoldl(
        fun(Byte, I) -> {Byte bxor lists:nth(I rem 4 + 1, Key), I + 1} end,
        0, binary_to_list(Data)),
    list_to_binary(Masked).

%% The next text frame, or an error after a second without one.
ws_recv(S) ->
    case gen_tcp:recv(S, 2, 1000) of
        {ok, <<_:4, Op:4, 0:1, Len0:7>>} ->
            Len = case Len0 of
                126 -> {ok, <<L:16>>} = gen_tcp:recv(S, 2, 1000), L;
                127 -> {ok, <<L:64>>} = gen_tcp:recv(S, 8, 1000), L;
                _ -> Len0
            end,
            {ok, Payload} = case Len of
                0 -> {ok, <<>>};
                _ -> gen_tcp:recv(S, Len, 1000)
            end,
            case Op of
                1 -> {ok, Payload};
                _ -> ws_recv(S)
            end;
        _ -> {error, nil}
    end.

ws_close(S) ->
    gen_tcp:close(S),
    nil.

%% Whether running `Fun` crashes, for checking what must panic.
crashes(Fun) ->
    try Fun() of
        _ -> false
    catch
        _:_ -> true
    end.
