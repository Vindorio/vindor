%% Helpers for the contract graph's vectors (`vindor/graph/embed`,
%% `vindor/graph/search`). A description's vector is stored as one signed
%% byte a dimension: a quarter of the size of f32, and precise enough to
%% rank a few thousand candidates.
-module(vindor_graph_ffi).
-export([quantize/1, dot_all/2, centre/1, pmap/2, bytes/1, md5_hex/1]).

%% A unit-length vector, each component scaled to -127..127.
quantize(Floats) ->
    << <<(q(X)):8/signed>> || X <- Floats >>.

q(X) -> max(-127, min(127, round(X * 127))).

%% The cosine of one f32 little-endian query against many byte vectors.
%% Rows are {Id, Blob}. Past a couple of thousand rows the work is split
%% over four processes.
dot_all(Query, Rows) ->
    case length(Rows) of
        N when N > 2000 ->
            lists:append(pmap(fun(Part) -> dots(Query, Part) end,
                              split(Rows, (N + 3) div 4)));
        _ -> dots(Query, Rows)
    end.

dots(Query, Rows) ->
    [{Id, dot(Query, Vec, 0.0) / 127} || {Id, Vec} <- Rows].

dot(<<A:32/float-little, RestA/binary>>, <<B:8/signed, RestB/binary>>, Acc) ->
    dot(RestA, RestB, Acc + A * B);
dot(_, _, Acc) ->
    Acc.

split([], _) -> [];
split(Rows, Size) when length(Rows) =< Size -> [Rows];
split(Rows, Size) ->
    {Head, Tail} = lists:split(Size, Rows),
    [Head | split(Tail, Size)].

%% The mean of byte vectors, at unit length, as an f32 little-endian blob.
centre([]) -> {error, nil};
centre([First | Rest]) ->
    Sums = lists:foldl(fun(Blob, Acc) -> lists:zipwith(fun erlang:'+'/2, bytes(Blob), Acc) end,
                       bytes(First), Rest),
    case math:sqrt(lists:sum([X * X || X <- Sums])) of
        Norm when Norm > 0 ->
            {ok, << <<(X / Norm):32/float-little>> || X <- Sums >>};
        _ -> {error, nil}
    end.

%% A byte vector as integers, -127 to 127.
bytes(Blob) -> [B || <<B:8/signed>> <= Blob].

%% The md5 of a text, in lowercase hex: how a published vector is keyed, so
%% anyone holding the same description can find its vector.
md5_hex(Text) -> binary:encode_hex(crypto:hash(md5, Text), lowercase).

%% Run F on each item in a process of its own; answers in the items' order.
pmap(F, Items) ->
    Parent = self(),
    Refs = [begin
                Ref = make_ref(),
                spawn_link(fun() -> Parent ! {Ref, F(Item)} end),
                Ref
            end || Item <- Items],
    [receive {Ref, Answer} -> Answer end || Ref <- Refs].
