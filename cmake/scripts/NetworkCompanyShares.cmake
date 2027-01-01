cmake_minimum_required(VERSION 3.17)

foreach(required OPENTTD_EXECUTABLE FIXTURE_FILE WORK_ROOT INFO_NUT MAIN_NUT PREPARE_NUT)
    if(NOT DEFINED ${required})
        message(FATAL_ERROR "Missing ${required}")
    endif()
endforeach()

string(REPLACE "\\" "/" OPENTTD_EXECUTABLE "${OPENTTD_EXECUTABLE}")
string(REPLACE "\\" "/" FIXTURE_FILE "${FIXTURE_FILE}")
string(REPLACE "\\" "/" WORK_ROOT "${WORK_ROOT}")

function(ps_quote out value)
    string(REPLACE "'" "''" escaped "${value}")
    set(${out} "'${escaped}'" PARENT_SCOPE)
endfunction()

function(sh_quote out value)
    string(REPLACE "'" "'\\''" escaped "${value}")
    set(${out} "'${escaped}'" PARENT_SCOPE)
endfunction()

function(write_launcher script exe workdir outlog errlog pidfile)
    if(CMAKE_HOST_WIN32)
        ps_quote(qexe "${exe}")
        ps_quote(qwork "${workdir}")
        ps_quote(qout "${outlog}")
        ps_quote(qerr "${errlog}")
        ps_quote(qpid "${pidfile}")
        set(arg_lines "")
        foreach(arg IN LISTS ARGN)
            ps_quote(qarg "\"${arg}\"")
            string(APPEND arg_lines "    ${qarg}\n")
        endforeach()
        file(WRITE "${script}"
"$env:OPENTTD_TEST_ACT_AS_FORCE = '1'\n$env:OPENTTD_TEST_SHARE_UI = '1'\n$p = Start-Process -FilePath ${qexe} -ArgumentList @(\n${arg_lines}) -WorkingDirectory ${qwork} -RedirectStandardOutput ${qout} -RedirectStandardError ${qerr} -PassThru -WindowStyle Hidden\nSet-Content -Path ${qpid} -Value $p.Id\n")
    else()
        sh_quote(qexe "${exe}")
        sh_quote(qwork "${workdir}")
        sh_quote(qout "${outlog}")
        sh_quote(qerr "${errlog}")
        sh_quote(qpid "${pidfile}")
        set(arg_text "")
        foreach(arg IN LISTS ARGN)
            sh_quote(qarg "${arg}")
            string(APPEND arg_text " ${qarg}")
        endforeach()
        file(WRITE "${script}"
"#!/bin/sh\ncd ${qwork} || exit 1\nexport OPENTTD_TEST_ACT_AS_FORCE=1\nexport OPENTTD_TEST_SHARE_UI=1\n${qexe}${arg_text} < /dev/null >${qout} 2>${qerr} &\necho \$! > ${qpid}\n")
    endif()
endfunction()

function(launch_process script out_result)
    if(CMAKE_HOST_WIN32)
        set(command powershell.exe -NoProfile -ExecutionPolicy Bypass -File "${script}")
    else()
        set(command sh "${script}")
    endif()
    execute_process(COMMAND ${command} RESULT_VARIABLE result
        OUTPUT_FILE "${script}.out" ERROR_FILE "${script}.err")
    set(${out_result} "${result}" PARENT_SCOPE)
endfunction()

function(pid_alive pidfile out_alive)
    set(alive FALSE)
    if(EXISTS "${pidfile}")
        file(READ "${pidfile}" pid)
        string(REGEX REPLACE "[^0-9]" "" pid "${pid}")
        if(NOT pid STREQUAL "")
            if(CMAKE_HOST_WIN32)
                execute_process(COMMAND powershell.exe -NoProfile -Command "if (Get-Process -Id ${pid} -ErrorAction SilentlyContinue) { exit 0 } else { exit 1 }"
                    RESULT_VARIABLE result OUTPUT_QUIET ERROR_QUIET)
                if(result EQUAL 0)
                    set(alive TRUE)
                endif()
            else()
                execute_process(COMMAND kill -0 "${pid}" RESULT_VARIABLE result OUTPUT_QUIET ERROR_QUIET)
                if(result EQUAL 0)
                    set(alive TRUE)
                endif()
            endif()
        endif()
    endif()
    set(${out_alive} "${alive}" PARENT_SCOPE)
endfunction()

function(kill_pid_file pidfile)
    if(NOT EXISTS "${pidfile}")
        return()
    endif()
    file(READ "${pidfile}" pid)
    string(REGEX REPLACE "[^0-9]" "" pid "${pid}")
    if(pid STREQUAL "")
        return()
    endif()
    if(CMAKE_HOST_WIN32)
        execute_process(COMMAND taskkill /PID "${pid}" /T /F OUTPUT_QUIET ERROR_QUIET)
    else()
        execute_process(COMMAND kill -9 "${pid}" OUTPUT_QUIET ERROR_QUIET)
    endif()
    foreach(i RANGE 1 20)
        pid_alive("${pidfile}" alive)
        if(NOT alive)
            break()
        endif()
        execute_process(COMMAND ${CMAKE_COMMAND} -E sleep 0.1 OUTPUT_QUIET ERROR_QUIET)
    endforeach()
endfunction()

function(kill_all)
    kill_pid_file("${WORK_ROOT}/srv/pid")
    kill_pid_file("${WORK_ROOT}/cli/pid")
endfunction()

function(processes_still_running out_text)
    set(text "")
    foreach(name srv cli)
        pid_alive("${WORK_ROOT}/${name}/pid" alive)
        if(alive)
            string(APPEND text "${name} ")
        endif()
    endforeach()
    set(${out_text} "${text}" PARENT_SCOPE)
endfunction()

function(read_logs out)
    set(text "")
    foreach(path IN LISTS ARGN)
        if(EXISTS "${path}")
            file(READ "${path}" part)
            string(APPEND text "${part}")
        endif()
    endforeach()
    set(${out} "${text}" PARENT_SCOPE)
endfunction()

function(read_test_logs out)
    set(text "")
    foreach(path
        "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log"
        "${WORK_ROOT}/cli/err.log" "${WORK_ROOT}/cli/out.log"
        "${WORK_ROOT}/cli/c_d1.log" "${WORK_ROOT}/cli/c_d2.log"
        "${WORK_ROOT}/cli/c_d3.log" "${WORK_ROOT}/cli/c_d4.log"
        "${WORK_ROOT}/cli/c_d5.log" "${WORK_ROOT}/cli/c_d6.log"
        "${WORK_ROOT}/cli/c_d7.log" "${WORK_ROOT}/cli/c_d7b.log"
        "${WORK_ROOT}/cli/c_d7c.log" "${WORK_ROOT}/cli/c_d8.log"
        "${WORK_ROOT}/cli/c_step2.log"
        "${WORK_ROOT}/cli/c_post1.log" "${WORK_ROOT}/cli/c_post2.log"
        "${WORK_ROOT}/cli/c_post3.log")
        if(EXISTS "${path}")
            file(READ "${path}" part)
            string(APPEND text "\n--- ${path} ---\n${part}")
        endif()
    endforeach()
    set(${out} "${text}" PARENT_SCOPE)
endfunction()

macro(fail_test message_text)
    kill_all()
    read_test_logs(failure_logs)
    file(REMOVE_RECURSE "${WORK_ROOT}")
    message(FATAL_ERROR "${message_text}${failure_logs}")
endmacro()

function(find_free_port out)
    set(port "")
    if(CMAKE_HOST_WIN32)
        set(script "${WORK_ROOT}/free_port.ps1")
        file(WRITE "${script}" "$l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)\n$l.Start()\n$p = $l.LocalEndpoint.Port\n$l.Stop()\nWrite-Output $p\n")
        execute_process(COMMAND powershell.exe -NoProfile -ExecutionPolicy Bypass -File "${script}"
            RESULT_VARIABLE result OUTPUT_VARIABLE value OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
        if(result EQUAL 0)
            set(port "${value}")
        endif()
    else()
        find_program(FREE_PORT_PYTHON NAMES python3 python)
        if(FREE_PORT_PYTHON)
            execute_process(COMMAND "${FREE_PORT_PYTHON}" -c "import socket; s=socket.socket(); s.bind(('127.0.0.1', 0)); print(s.getsockname()[1]); s.close()"
                RESULT_VARIABLE result OUTPUT_VARIABLE value OUTPUT_STRIP_TRAILING_WHITESPACE ERROR_QUIET)
            if(result EQUAL 0)
                set(port "${value}")
            endif()
        endif()
    endif()
    if(NOT port MATCHES "^[0-9]+$")
        string(RANDOM LENGTH 4 ALPHABET "123456789" random_port)
        set(port "4${random_port}")
    endif()
    set(${out} "${port}" PARENT_SCOPE)
endfunction()

function(wait_for_any out timeout_ms)
    math(EXPR iterations "${timeout_ms} / 100 + 1")
    set(found "")
    foreach(i RANGE 1 ${iterations})
        read_logs(content "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
        foreach(text IN LISTS ARGN)
            string(FIND "${content}" "${text}" position)
            if(NOT position EQUAL -1)
                set(found "${text}")
                break()
            endif()
        endforeach()
        if(NOT found STREQUAL "")
            break()
        endif()
        execute_process(COMMAND ${CMAKE_COMMAND} -E sleep 0.1 OUTPUT_QUIET ERROR_QUIET)
    endforeach()
    set(${out} "${found}" PARENT_SCOPE)
endfunction()

function(wait_for_file_text out path text timeout_ms)
    math(EXPR iterations "${timeout_ms} / 100 + 1")
    set(found FALSE)
    foreach(i RANGE 1 ${iterations})
        if(EXISTS "${path}")
            file(READ "${path}" content)
            string(FIND "${content}" "${text}" position)
            if(NOT position EQUAL -1)
                set(found TRUE)
                break()
            endif()
        endif()
        execute_process(COMMAND ${CMAKE_COMMAND} -E sleep 0.1 OUTPUT_QUIET ERROR_QUIET)
    endforeach()
    set(${out} "${found}" PARENT_SCOPE)
endfunction()

file(REMOVE_RECURSE "${WORK_ROOT}")
file(MAKE_DIRECTORY
    "${WORK_ROOT}/prep/game/gs"
    "${WORK_ROOT}/prep/scripts"
    "${WORK_ROOT}/prep_on/game/gs"
    "${WORK_ROOT}/prep_on/scripts"
    "${WORK_ROOT}/srv/game/gs"
    "${WORK_ROOT}/srv/scripts"
    "${WORK_ROOT}/cli/scripts"
)

# Move the old fixture near the end of a month so the first monthly event happens quickly,
# while leaving enough time for the share dialog steps before the month changes.
# Turn company shares off during the date move so AI companies do not buy shares before the test.
configure_file("${FIXTURE_FILE}" "${WORK_ROOT}/prep/fixture.sav" COPYONLY)
configure_file("${INFO_NUT}" "${WORK_ROOT}/prep/game/gs/info.nut" COPYONLY)
configure_file("${PREPARE_NUT}" "${WORK_ROOT}/prep/game/gs/main.nut" COPYONLY)
file(WRITE "${WORK_ROOT}/prep/openttd.cfg" "[gui]\nautosave_on_exit = true\n")
file(WRITE "${WORK_ROOT}/prep/scripts/game_start.scr" "setting economy.company_shares 0\n")
execute_process(COMMAND "${OPENTTD_EXECUTABLE}"
    -x -c openttd.cfg -g fixture.sav -snull -mnull -vnull:ticks=1600 -d script=1 -Q
    WORKING_DIRECTORY "${WORK_ROOT}/prep"
    RESULT_VARIABLE prep_result OUTPUT_VARIABLE prep_out ERROR_VARIABLE prep_err
)
if(NOT prep_result EQUAL 0 OR NOT EXISTS "${WORK_ROOT}/prep/save/autosave/exit.sav")
    message(FATAL_ERROR "Failed to prepare network fixture\n--- output ---\n${prep_out}\n--- errors ---\n${prep_err}")
endif()

# Turn company shares back on without moving the date.
configure_file("${WORK_ROOT}/prep/save/autosave/exit.sav" "${WORK_ROOT}/prep_on/fixture.sav" COPYONLY)
configure_file("${INFO_NUT}" "${WORK_ROOT}/prep_on/game/gs/info.nut" COPYONLY)
configure_file("${PREPARE_NUT}" "${WORK_ROOT}/prep_on/game/gs/main.nut" COPYONLY)
file(WRITE "${WORK_ROOT}/prep_on/openttd.cfg" "[gui]\nautosave_on_exit = true\n")
file(WRITE "${WORK_ROOT}/prep_on/scripts/game_start.scr" "setting economy.company_shares 1\n")
execute_process(COMMAND "${OPENTTD_EXECUTABLE}"
    -x -c openttd.cfg -g fixture.sav -snull -mnull -vnull:ticks=1 -d script=1 -Q
    WORKING_DIRECTORY "${WORK_ROOT}/prep_on"
    RESULT_VARIABLE prep_on_result OUTPUT_VARIABLE prep_on_out ERROR_VARIABLE prep_on_err
)
if(NOT prep_on_result EQUAL 0 OR NOT EXISTS "${WORK_ROOT}/prep_on/save/autosave/exit.sav")
    message(FATAL_ERROR "Failed to prepare network fixture settings\n--- output ---\n${prep_on_out}\n--- errors ---\n${prep_on_err}")
endif()

find_free_port(PORT)
configure_file("${INFO_NUT}" "${WORK_ROOT}/srv/game/gs/info.nut" COPYONLY)
configure_file("${MAIN_NUT}" "${WORK_ROOT}/srv/game/gs/main.nut" COPYONLY)
file(WRITE "${WORK_ROOT}/srv/scripts/on_server_connect.scr" "setting ai.ai_in_multiplayer 0\nmove 2 4\n")
file(WRITE "${WORK_ROOT}/srv/openttd.cfg" "[network]\nserver_port = ${PORT}\n[gui]\nautosave_on_exit = false\n")
file(WRITE "${WORK_ROOT}/cli/openttd.cfg" "[network]\nserver_port = ${PORT}\nclient_name = ShareClient1\n[gui]\nautosave_on_exit = false\n")
file(WRITE "${WORK_ROOT}/cli/scripts/on_client.scr" "schedule in-ticks 20 scripts/d0.scr\n")
file(WRITE "${WORK_ROOT}/cli/scripts/d0.scr" "buy_shares 3 1\nschedule in-ticks 20 scripts/d1.scr\n")
file(WRITE "${WORK_ROOT}/cli/scripts/d1.scr"
    "script c_d1.log\ndump_shares\nshare_ui click 2 buy\nshare_ui dump\nbuy_shares 3 1\nschedule in-ticks 15 scripts/d2.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/d2.scr"
    "script c_d2.log\ndump_shares\nshare_ui dump\nshare_ui yes\nshare_ui dump\ndump_shares\nschedule in-ticks 15 scripts/d3.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/d3.scr"
    "script c_d3.log\nshare_ui yes\nshare_ui dump\nschedule in-ticks 15 scripts/d4.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/d4.scr"
    "script c_d4.log\ndump_shares\nshare_ui click 2 buy\nshare_ui dump\nbuy_shares 3 1\nschedule in-ticks 15 scripts/d5.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/d5.scr"
    "script c_d5.log\ndump_shares\nshare_ui dump\nshare_ui yes\nshare_ui dump\ndump_shares\nschedule in-ticks 15 scripts/d6.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/d6.scr"
    "script c_d6.log\nshare_ui yes\nshare_ui dump\nschedule in-ticks 15 scripts/d7.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/d7.scr"
    "script c_d7.log\ndump_shares\nact_as 2\nsay \"CS: chat identity test\"\nschedule in-ticks 15 scripts/d7b.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/d7b.scr"
    "script c_d7b.log\nstop_acting\nschedule in-ticks 10 scripts/d7c.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/d7c.scr"
    "script c_d7c.log\nshare_ui click 2 sell shift\nshare_ui dump\nsell_shares 2 1\nschedule in-ticks 20 scripts/d8.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/d8.scr"
    "script c_d8.log\ndump_shares\nshare_ui dump\nshare_ui yes\nshare_ui dump\ndump_shares\nshare_ui no\nshare_ui dump\ndump_shares\nschedule on-next-calendar-month scripts/month1.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/month1.scr" "schedule on-next-calendar-month scripts/step2.scr\n")
file(WRITE "${WORK_ROOT}/cli/scripts/step2.scr"
    "script c_step2.log\ndump_shares\nact_as 2 force\nsay \"CS: chat rejection test\"\nbuy_shares 4 1\nschedule in-ticks 30 scripts/post1.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/post1.scr"
    "script c_post1.log\nstop_acting\ndump_shares\nshare_ui click 3 buy\nshare_ui dump\nschedule in-ticks 15 scripts/post2.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/post2.scr"
    "script c_post2.log\nshare_ui dump\ndump_shares\nshare_ui click 3 buy ctrl\nshare_ui dump\nschedule in-ticks 15 scripts/post3.scr\nscript\n")
file(WRITE "${WORK_ROOT}/cli/scripts/post3.scr"
    "script c_post3.log\nshare_ui dump\ndump_shares\nscript\n")

if(CMAKE_HOST_WIN32)
    set(LAUNCH_SERVER "${WORK_ROOT}/run_server.ps1")
    set(LAUNCH_CLIENT "${WORK_ROOT}/run_client.ps1")
else()
    set(LAUNCH_SERVER "${WORK_ROOT}/run_server.sh")
    set(LAUNCH_CLIENT "${WORK_ROOT}/run_client.sh")
endif()

write_launcher("${LAUNCH_SERVER}" "${OPENTTD_EXECUTABLE}" "${WORK_ROOT}/srv"
    "${WORK_ROOT}/srv/out.log" "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/pid"
    "-D" "127.0.0.1:${PORT}" "-x" "-c" "${WORK_ROOT}/srv/openttd.cfg"
    "-g" "${WORK_ROOT}/prep_on/save/autosave/exit.sav" "-d" "script=2,desync=1,net=3" "-Q")
launch_process("${LAUNCH_SERVER}" server_launch_result)
if(NOT server_launch_result EQUAL 0)
    fail_test("Failed to start the dedicated server")
endif()

wait_for_any(listening 30000 "Listening on")
if(listening STREQUAL "")
    fail_test("Dedicated server did not start listening")
endif()

wait_for_any(ready 10000 "CS: ready")
if(ready STREQUAL "")
    fail_test("Server GameScript did not start")
endif()

write_launcher("${LAUNCH_CLIENT}" "${OPENTTD_EXECUTABLE}" "${WORK_ROOT}/cli"
    "${WORK_ROOT}/cli/out.log" "${WORK_ROOT}/cli/err.log" "${WORK_ROOT}/cli/pid"
    "-x" "-c" "${WORK_ROOT}/cli/openttd.cfg" "-n" "127.0.0.1:${PORT}#0"
    "-snull" "-mnull" "-vnull:ticks=100000000,realtime" "-d" "desync=1" "-Q")
launch_process("${LAUNCH_CLIENT}" client_launch_result)
if(NOT client_launch_result EQUAL 0)
    fail_test("Failed to start the test client")
endif()

wait_for_any(joined 30000 "joined as ShareClient1")
if(joined STREQUAL "")
    fail_test("Client did not join the server")
endif()

wait_for_file_text(dialogs_done "${WORK_ROOT}/cli/c_d8.log" "Console log file closed" 30000)
if(NOT dialogs_done)
    fail_test("Client did not finish the share dialog steps")
endif()

wait_for_any(bought_more 10000 "CS: bought_more=")
if(bought_more STREQUAL "")
    fail_test("Server did not observe both confirmed share purchases")
endif()

wait_for_any(event 150000 "CS: revoked=")
if(event STREQUAL "")
    fail_test("Server did not revoke share control at the first month")
endif()

wait_for_file_text(step2_done "${WORK_ROOT}/cli/c_step2.log" "Console log file closed" 90000)
if(NOT step2_done)
    fail_test("Client did not finish its second scheduled script")
endif()

# Give the server time to process the command that raced with the revoked control.
execute_process(COMMAND ${CMAKE_COMMAND} -E sleep 2 OUTPUT_QUIET ERROR_QUIET)
pid_alive("${WORK_ROOT}/cli/pid" client_alive)
if(NOT client_alive)
    fail_test("Client was disconnected after the rejected command")
endif()

wait_for_file_text(post3_done "${WORK_ROOT}/cli/c_post3.log" "Console log file closed" 30000)
if(NOT post3_done)
    fail_test("Client did not finish the no-dialog and Ctrl-click share steps")
endif()

kill_all()

read_logs(server_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
read_logs(client_log "${WORK_ROOT}/cli/err.log" "${WORK_ROOT}/cli/out.log")
foreach(step d1 d2 d3 d4 d5 d6 d7 d7b d7c d8 step2 post1 post2 post3)
    read_logs(${step}_log "${WORK_ROOT}/cli/c_${step}.log")
endforeach()

set(errors "")

macro(expect_log_text log_var need_text context)
    string(FIND "${${log_var}}" "${need_text}" pos)
    if(pos EQUAL -1)
        string(APPEND errors "${context} missing: ${need_text}\n")
    endif()
endmacro()

macro(reject_log_text log_var forbidden_text context)
    string(FIND "${${log_var}}" "${forbidden_text}" pos)
    if(NOT pos EQUAL -1)
        string(APPEND errors "${context} must not contain: ${forbidden_text}\n")
    endif()
endmacro()

foreach(need
    "CS: setup=true,true owned=46 controller=-1"
    "CS: price_changed owned=46"
    "CS: bought=true owned=51 controller=3"
    "CS: count_changed=true owned=51 other=22 unowned=2"
    "CS: bought_more=true owned=53 controller=3"
    "CS: month=1"
    "CS: revoked=true owned=0 controller=-1"
    "Rejecting command from client #2 (IP: 127.0.0.1) of company #4 due to calling a command as company #2."
)
    string(FIND "${server_log}" "${need}" pos)
    if(pos EQUAL -1)
        string(APPEND errors "Server log missing: ${need}\n")
    endif()
endforeach()

string(FIND "${server_log}" "Kicking client #2" kick_pos)
if(NOT kick_pos EQUAL -1)
    string(APPEND errors "Server kicked the client instead of rejecting the command\n")
endif()

string(REGEX MATCH "CS: president=([^\r\n]*)" president_match "${server_log}")
set(president_name "")
if(president_match)
    set(president_name "${CMAKE_MATCH_1}")
    string(STRIP "${president_name}" president_name)
endif()
if(president_name STREQUAL "")
    string(APPEND errors "Server log missing company #2 president name\n")
else()
    string(REGEX MATCHALL "[^\r\n]*CS: chat identity test[^\r\n]*" chat_lines "${server_log}")
    set(chat_ok FALSE)
    foreach(line IN LISTS chat_lines)
        string(FIND "${line}" "${president_name}" name_pos)
        string(FIND "${line}" "ShareClient1" client_pos)
        if(NOT name_pos EQUAL -1 AND client_pos EQUAL -1)
            set(chat_ok TRUE)
        endif()
    endforeach()
    if(NOT chat_ok)
        string(APPEND errors "Server chat log does not use the controlled company identity '${president_name}'\n")
    endif()

    # A client that does not control the company it acts as must chat as its own client identity.
    string(REGEX MATCHALL "[^\r\n]*CS: chat rejection test[^\r\n]*" reject_chat_lines "${server_log}")
    set(reject_chat_ok FALSE)
    foreach(line IN LISTS reject_chat_lines)
        string(FIND "${line}" "ShareClient1" client_pos)
        string(FIND "${line}" "${president_name}" name_pos)
        if(NOT client_pos EQUAL -1 AND name_pos EQUAL -1)
            set(reject_chat_ok TRUE)
        endif()
    endforeach()
    if(NOT reject_chat_ok)
        string(APPEND errors "Server chat log does not fall back to the client identity for a rejected acting chat\n")
    endif()
endif()

# Initial buy dialog shows the old price, and the stock contains the near-control news.
expect_log_text(d1_log "SHARES: company=1 unowned=29 price=1" "First dialog step")
expect_log_text(d1_log "SHARES_OWNER: company=1 owner=3 count=46" "First dialog step")
expect_log_text(d1_log "SHARES_FINANCE: company=3 trading=47 dividends=0" "First dialog step")
expect_log_text(d1_log "SHARES_FINANCE: company=2 trading=-1 dividends=0" "First dialog step")
expect_log_text(d1_log "SHARE_DIALOG: present caption=\"Confirm share purchase\" message=\"Buying 5 shares will cost £5. Do you want to continue?\"" "First buy dialog")
expect_log_text(d1_log "SHARES_NEWS: Major shareholder! - Unnamed now owns 25 shares in Unnamed, near control!" "Near-control news")

# A changed price re-shows the buy dialog and does not buy until the user confirms again.
expect_log_text(d2_log "SHARES: company=1 unowned=29 price=9998" "Changed price step")
expect_log_text(d2_log "SHARES_FINANCE: company=3 trading=48 dividends=0" "Changed price step")
expect_log_text(d2_log "SHARES_FINANCE: company=2 trading=-2 dividends=0" "Changed price step")
expect_log_text(d2_log "SHARE_UI: answered yes" "Changed price dialog")
expect_log_text(d2_log "SHARE_DIALOG: present caption=\"Confirm share purchase\" message=\"Buying 5 shares will cost £49,990. Do you want to continue?\"" "Changed price dialog")
expect_log_text(d2_log "SHARES_OWNER: company=1 owner=3 count=46" "Changed price dialog")
reject_log_text(d2_log "SHARES_OWNER: company=1 owner=3 count=51" "Changed price dialog")
expect_log_text(d3_log "SHARE_UI: answered yes" "Second buy confirmation")
expect_log_text(d3_log "SHARE_DIALOG: none" "Second buy confirmation")

# The confirmed purchase takes control, creates control news and records finance totals.
expect_log_text(d4_log "SHARES: company=1 unowned=24 price=9998" "Control purchase step")
expect_log_text(d4_log "SHARES_OWNER: company=1 owner=3 count=51" "Control purchase step")
expect_log_text(d4_log "SHARES_CONTROL: company=1 controller=3" "Control purchase step")
expect_log_text(d4_log "SHARES_FINANCE: company=3 trading=50038 dividends=0" "Control purchase step")
expect_log_text(d4_log "SHARES_FINANCE: company=1 trading=-50036 dividends=0" "Control purchase step")
expect_log_text(d4_log "SHARES_NEWS: Share control! - Unnamed now owns 51 shares in Unnamed and controls it!" "Control news")
expect_log_text(d4_log "SHARE_DIALOG: present caption=\"Confirm share purchase\" message=\"Buying 5 shares will cost £49,990. Do you want to continue?\"" "Second buy dialog")

# A changed share count re-shows the buy dialog with the reduced count and cost.
expect_log_text(d5_log "SHARES: company=1 unowned=2 price=9998" "Changed count step")
expect_log_text(d5_log "SHARES_OWNER: company=1 owner=0 count=22" "Changed count step")
expect_log_text(d5_log "SHARES_OWNER: company=1 owner=3 count=51" "Changed count step")
expect_log_text(d5_log "SHARES_FINANCE: company=0 trading=219956 dividends=0" "Changed count step")
expect_log_text(d5_log "SHARES_FINANCE: company=1 trading=-269992 dividends=0" "Changed count step")
expect_log_text(d5_log "SHARES_FINANCE: company=2 trading=-3 dividends=0" "Changed count step")
expect_log_text(d5_log "SHARES_FINANCE: company=3 trading=50039 dividends=0" "Changed count step")
expect_log_text(d5_log "SHARE_UI: answered yes" "Changed count dialog")
expect_log_text(d5_log "SHARE_DIALOG: present caption=\"Confirm share purchase\" message=\"Buying 2 shares will cost £19,996. Do you want to continue?\"" "Changed count dialog")
reject_log_text(d5_log "SHARES_OWNER: company=1 owner=3 count=53" "Changed count dialog")
expect_log_text(d6_log "SHARE_UI: answered yes" "Reduced count confirmation")
expect_log_text(d6_log "SHARE_DIALOG: none" "Reduced count confirmation")

# The reduced purchase completes, and chat uses the controlled company identity.
expect_log_text(d7_log "SHARES: company=1 unowned=0 price=9998" "Reduced count purchase")
expect_log_text(d7_log "SHARES_OWNER: company=1 owner=3 count=53" "Reduced count purchase")
expect_log_text(d7_log "SHARES_FINANCE: company=3 trading=70035 dividends=0" "Reduced count purchase")
expect_log_text(d7_log "SHARES_FINANCE: company=1 trading=-289988 dividends=0" "Reduced count purchase")
expect_log_text(d7_log "Now acting as company #2." "Chat identity step")
expect_log_text(d7b_log "Stopped acting as another company." "Stop acting step")
expect_log_text(d7c_log "SHARE_DIALOG: present caption=\"Sell shares and lose control?\" message=\"Selling these shares will take your ownership below 51 shares. Your company will lose control of this company. Continue?\"" "Sell control dialog")

# A changed share count re-shows the sell control dialog and does not sell on the first yes.
expect_log_text(d8_log "SHARES: company=1 unowned=1 price=9998" "Changed sell count step")
expect_log_text(d8_log "SHARES_OWNER: company=1 owner=3 count=52" "Changed sell count step")
expect_log_text(d8_log "SHARES_FINANCE: company=3 trading=60037 dividends=0" "Changed sell count step")
expect_log_text(d8_log "SHARES_FINANCE: company=1 trading=-279990 dividends=0" "Changed sell count step")
expect_log_text(d8_log "SHARE_UI: answered yes" "Sell control dialog")
expect_log_text(d8_log "SHARE_DIALOG: present caption=\"Sell shares and lose control?\" message=\"Selling these shares will take your ownership below 51 shares. Your company will lose control of this company. Continue?\"" "Sell control re-show")
reject_log_text(d8_log "SHARES_OWNER: company=1 owner=3 count=51" "Sell control re-show")
expect_log_text(d8_log "SHARE_UI: answered no" "Sell control cancel")
expect_log_text(d8_log "SHARE_DIALOG: none" "Sell control cancel")
expect_log_text(d8_log "SHARES_CONTROL: company=1 controller=3" "Sell control cancel")

# The monthly dividend and revocation update the final share finance totals.
expect_log_text(step2_log "SHARES: company=1 unowned=53 price=9922" "Final share state")
expect_log_text(step2_log "SHARES_OWNER: company=1 owner=0 count=22" "Final share state")
expect_log_text(step2_log "SHARES_CONTROL: company=1 controller=-1" "Final share state")
expect_log_text(step2_log "SHARES_FINANCE: company=0 trading=219956 dividends=-2178" "Final finance totals")
expect_log_text(step2_log "SHARES_FINANCE: company=1 trading=235954 dividends=7326" "Final finance totals")
expect_log_text(step2_log "SHARES_FINANCE: company=2 trading=-3 dividends=3" "Final finance totals")
expect_log_text(step2_log "SHARES_FINANCE: company=3 trading=-455907 dividends=-5151" "Final finance totals")

# A cheap buy that does not give control opens no confirmation dialog and buys 5 shares.
expect_log_text(post1_log "SHARE_DIALOG: none" "No-dialog buy click")
expect_log_text(post1_log "SHARES: company=2 unowned=72 price=1" "No-dialog buy start")
expect_log_text(post1_log "SHARES_OWNER: company=2 owner=3 count=3" "No-dialog buy start")
expect_log_text(post2_log "SHARE_DIALOG: none" "No-dialog buy result")
expect_log_text(post2_log "SHARES: company=2 unowned=67 price=1" "No-dialog buy result")
expect_log_text(post2_log "SHARES_OWNER: company=2 owner=3 count=8" "No-dialog buy result")
expect_log_text(post2_log "SHARES_FINANCE: company=2 trading=-8 dividends=6" "No-dialog buy result")
expect_log_text(post2_log "SHARES_FINANCE: company=3 trading=-455902 dividends=-5154" "No-dialog buy result")

# A Ctrl-click buy buys 1 share, not the default 5 shares.
expect_log_text(post3_log "SHARE_DIALOG: none" "Ctrl-click buy result")
expect_log_text(post3_log "SHARES: company=2 unowned=66 price=1" "Ctrl-click buy result")
expect_log_text(post3_log "SHARES_OWNER: company=2 owner=3 count=9" "Ctrl-click buy result")
expect_log_text(post3_log "SHARES_FINANCE: company=2 trading=-9 dividends=6" "Ctrl-click buy result")
expect_log_text(post3_log "SHARES_FINANCE: company=3 trading=-455901 dividends=-5154" "Ctrl-click buy result")
reject_log_text(post3_log "SHARES_OWNER: company=2 owner=3 count=13" "Ctrl-click buy result")

processes_still_running(running)
if(NOT running STREQUAL "")
    string(APPEND errors "Test processes still running after cleanup: ${running}\n")
endif()

if(errors)
    read_test_logs(all_logs)
    message(FATAL_ERROR "Network company shares test failed:\n${errors}${all_logs}")
endif()

file(REMOVE_RECURSE "${WORK_ROOT}")
