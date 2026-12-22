%% Helpers for `vindor/embed/wordpiece` and `vindor/embed/model2vec`: Unicode character
%% classes the BERT tokenizer needs, and the one hot loop (averaging rows of
%% the embedding table), which is much faster on binaries than on lists.
-module(vindor_embed_ffi).
-export([is_control/1, is_whitespace/1, is_punctuation/1, is_nonspacing_mark/1,
         nfd/1, mean_rows/4, put_model/2, get_model/1, dot_all/2]).

%% The dot product of one f32 little-endian blob against many. Both sides are
%% unit length, so this is the cosine. Rows are {Id, Blob}.
dot_all(Query, Rows) ->
    [{Id, dot(Query, Vec, 0.0)} || {Id, Vec} <- Rows].

dot(<<A:32/float-little, RestA/binary>>, <<B:32/float-little, RestB/binary>>, Acc) ->
    dot(RestA, RestB, Acc + A * B);
dot(_, _, Acc) ->
    Acc.

%% BERT's `clean_text` drops "other" characters (control, format,
%% unassigned, private use), except tab, newline and return, which count as
%% whitespace.
is_control(C) when C =:= $\t; C =:= $\n; C =:= $\r -> false;
is_control(C) ->
    case category(C) of
        {other, _} -> true;
        _ -> false
    end.

is_whitespace(C) when C =:= $\s; C =:= $\t; C =:= $\n; C =:= $\r -> true;
is_whitespace(C) -> category(C) =:= {separator, space}.

%% ASCII symbols count as punctuation too, as in BERT.
is_punctuation(C) when (C >= 33 andalso C =< 47); (C >= 58 andalso C =< 64);
                       (C >= 91 andalso C =< 96); (C >= 123 andalso C =< 126) -> true;
is_punctuation(C) ->
    case category(C) of
        {punctuation, _} -> true;
        _ -> false
    end.

is_nonspacing_mark(C) -> category(C) =:= {mark, non_spacing}.

category(C) ->
    try unicode_util:category(C)
    catch _:_ -> {other, not_assigned}
    end.

nfd(Text) ->
    case unicode:characters_to_nfd_binary(Text) of
        Bin when is_binary(Bin) -> Bin;
        _ -> Text
    end.

%% The L2-normalised mean of the first `Dims` floats of each row `Id` in a
%% little-endian f32 table whose rows are `RowDims` floats wide. `error` when
%% there are no ids or the mean is zero.
mean_rows(_Table, [], _RowDims, _Dims) -> {error, nil};
mean_rows(Table, Ids, RowDims, Dims) ->
    Row = fun(Id) ->
        [X || <<X:32/float-little>> <= binary:part(Table, Id * RowDims * 4, Dims * 4)]
    end,
    [First | More] = Ids,
    Sum = lists:foldl(
        fun(Id, Acc) -> lists:zipwith(fun(A, B) -> A + B end, Row(Id), Acc) end,
        Row(First), More),
    Norm = math:sqrt(lists:foldl(fun(X, A) -> A + X * X end, 0.0, Sum)),
    case Norm > 0.0 of
        true -> {ok, [X / Norm || X <- Sum]};
        false -> {error, nil}
    end.

%% The loaded model lives in persistent_term: read by every request, written
%% once at startup. Large binaries in it aren't copied on read.
put_model(Key, Model) -> persistent_term:put({vindor_embed, Key}, Model), nil.

get_model(Key) ->
    try {ok, persistent_term:get({vindor_embed, Key})}
    catch error:badarg -> {error, nil}
    end.
