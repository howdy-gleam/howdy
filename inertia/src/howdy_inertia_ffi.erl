-module(howdy_inertia_ffi).
-export([put_state/1, get_state/0, restore_state/1, cached/1, cache/2, md5_hex/1,
         random_id/0, now_ms/0, mark_page/0, take_page_mark/0,
         warn_at_most_every/2]).

-define(STATE, howdy_inertia_state).

%% The Inertia configuration of the request this process is handling. The
%% middleware sets it and the handler, which runs in the same process, reads
%% it. Returns what was there before, so the middleware can restore it.
put_state(State) ->
    case erlang:put(?STATE, State) of
        undefined -> {error, nil};
        Previous -> {ok, Previous}
    end.

get_state() ->
    case erlang:get(?STATE) of
        undefined -> {error, nil};
        State -> {ok, State}
    end.

restore_state({ok, Previous}) ->
    erlang:put(?STATE, Previous),
    nil;
restore_state({error, nil}) ->
    erlang:erase(?STATE),
    nil.

%% Parsed Vite manifests, kept across requests. They change only when the
%% assets are rebuilt, so persistent_term's costly writes are rare.
cached(Key) ->
    try persistent_term:get({howdy_inertia, Key}) of
        Value -> {ok, Value}
    catch
        error:badarg -> {error, nil}
    end.

cache(Key, Value) ->
    persistent_term:put({howdy_inertia, Key}, Value),
    nil.

md5_hex(Bits) ->
    string:lowercase(binary:encode_hex(erlang:md5(Bits))).

%% A live socket's id, sent back by the browser as X-Socket-Id.
random_id() ->
    string:lowercase(binary:encode_hex(crypto:strong_rand_bytes(16))).

now_ms() ->
    erlang:system_time(millisecond).

%% Whether the handler answered with an Inertia page, so the middleware
%% leaves an error status it chose alone.
mark_page() ->
    erlang:put(howdy_inertia_page, true),
    nil.

take_page_mark() ->
    erlang:erase(howdy_inertia_page) =:= true.

%% Whether to log a warning under `Key` now: the first time, then at most
%% once every `IntervalMs`.
warn_at_most_every(Key, IntervalMs) ->
    Now = erlang:monotonic_time(millisecond),
    Term = {howdy_inertia_warned, Key},
    case persistent_term:get(Term, undefined) of
        Last when is_integer(Last), Now - Last < IntervalMs -> false;
        _ -> persistent_term:put(Term, Now), true
    end.
