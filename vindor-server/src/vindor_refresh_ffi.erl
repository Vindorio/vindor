%% Helpers for `vindor/ops/refresh`: run one of the repo's shell scripts and say how
%% it ended, and run a function where any crash comes back as a value.
-module(vindor_refresh_ffi).
-export([run_script/1]).

%% Run `bash Script`. Each line it prints goes to this server's output (the
%% host's log); the last 40 come back, with `ok` on exit status 0.
run_script(Script) ->
    case os:find_executable("bash") of
        false -> {error, {-1, <<"bash is not installed">>}};
        Bash ->
            try
                Port = open_port({spawn_executable, Bash},
                                 [exit_status, stderr_to_stdout, binary,
                                  {line, 4096},
                                  {args, [unicode:characters_to_list(Script)]}]),
                collect(Port, [])
            catch
                error:Reason ->
                    {error, {-1, iolist_to_binary(io_lib:format("~p", [Reason]))}}
            end
    end.

collect(Port, Lines) ->
    receive
        {Port, {data, {_, Line}}} ->
            io:put_chars([<<"  ">>, Line, <<"\n">>]),
            collect(Port, lists:sublist([Line | Lines], 40));
        {Port, {exit_status, 0}} -> {ok, tail(Lines)};
        {Port, {exit_status, Code}} -> {error, {Code, tail(Lines)}}
    end.

tail(Lines) -> iolist_to_binary(lists:join(<<"\n">>, lists:reverse(Lines))).
