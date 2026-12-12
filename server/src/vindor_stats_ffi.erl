%% Helpers for `vindor/stats/http`: the HTTP client hands back gzip bytes as they
%% arrived, so the body is inflated here. A zip archive is opened in memory:
%% nothing is written to disk.
-module(vindor_stats_ffi).
-export([gunzip/1, unzip_entry/2, tally/4, tallies/0, now_ms/0]).

%% A count of the requests this run has sent, by host: how many, how many
%% were refused with 429, and when the first began and the last ended.
tally(Host, Status, Began, Ended) ->
    Tab = tally_table(),
    Refused = case Status of 429 -> 1; _ -> 0 end,
    case ets:lookup(Tab, Host) of
        [] -> ets:insert(Tab, {Host, 1, Refused, Began, Ended});
        [{_, N, R, First, _}] ->
            ets:insert(Tab, {Host, N + 1, R + Refused, First, Ended})
    end,
    nil.

tallies() -> ets:tab2list(tally_table()).

tally_table() ->
    case ets:whereis(vindor_stats_tally) of
        undefined -> ets:new(vindor_stats_tally, [named_table, public, set]);
        _ -> vindor_stats_tally
    end.

now_ms() -> erlang:system_time(millisecond).

%% The contents of the first file in the archive whose name starts with Prefix.
unzip_entry(Bin, Prefix) ->
    try
        {ok, Files} = zip:unzip(Bin, [memory]),
        Wanted = binary_to_list(Prefix),
        case [Data || {Name, Data} <- Files, lists:prefix(Wanted, Name)] of
            [Data | _] -> {ok, Data};
            [] -> {error, nil}
        end
    catch _:_ -> {error, nil}
    end.

gunzip(Bin) ->
    try {ok, zlib:gunzip(Bin)}
    catch _:_ -> {error, nil}
    end.
