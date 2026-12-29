cmake_minimum_required(VERSION 3.17)

foreach(required OPENTTD_EXECUTABLE FIXTURE_FILE WORK_ROOT)
    if(NOT DEFINED ${required})
        message(FATAL_ERROR "Missing ${required}")
    endif()
endforeach()

if(NOT DEFINED EXPECT_TIMEOUT)
    set(EXPECT_TIMEOUT OFF)
endif()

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
"$p = Start-Process -FilePath ${qexe} -ArgumentList @(\n${arg_lines}) -WorkingDirectory ${qwork} -RedirectStandardOutput ${qout} -RedirectStandardError ${qerr} -PassThru -WindowStyle Hidden\nSet-Content -Path ${qpid} -Value $p.Id\n")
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
"#!/bin/sh\ncd ${qwork} || exit 1\n${qexe}${arg_text} < /dev/null >${qout} 2>${qerr} &\necho \$! > ${qpid}\n")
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
endfunction()

function(kill_all)
    kill_pid_file("${WORK_ROOT}/srv/pid")
    kill_pid_file("${WORK_ROOT}/cli1/pid")
    kill_pid_file("${WORK_ROOT}/cli2/pid")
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

function(read_client_state save_file chk_dir out_log)
    set(log_text "")
    if(EXISTS "${save_file}")
        execute_process(COMMAND "${OPENTTD_EXECUTABLE}"
            -c "${chk_dir}/openttd.cfg"
            -g "${save_file}"
            -snull -mnull -vnull:ticks=20 -Q
            WORKING_DIRECTORY "${chk_dir}"
        )
        if(EXISTS "${chk_dir}/check.log")
            file(READ "${chk_dir}/check.log" log_text)
        endif()
    endif()
    set(${out_log} "${log_text}" PARENT_SCOPE)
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

file(REMOVE_RECURSE "${WORK_ROOT}")
file(MAKE_DIRECTORY
    "${WORK_ROOT}/srv"
    "${WORK_ROOT}/cli1"
    "${WORK_ROOT}/cli2"
    "${WORK_ROOT}/chk1/scripts"
    "${WORK_ROOT}/chk2/scripts"
)

if(NOT EXPECT_TIMEOUT)
    # Prepare a fixture copy where company C is in its seventh bankruptcy month
    # with a buyout offer pending. A dedicated server runs in real time, so
    # waiting seven full game months is too slow.
    file(MAKE_DIRECTORY "${WORK_ROOT}/prep/game/gs")
    set(TRACK_ACCESS_SOURCE_DIR "${CMAKE_CURRENT_LIST_DIR}/../../regression/track_access")
    configure_file("${TRACK_ACCESS_SOURCE_DIR}/info.nut" "${WORK_ROOT}/prep/game/gs/info.nut" COPYONLY)
    configure_file("${TRACK_ACCESS_SOURCE_DIR}/network_prepare.nut" "${WORK_ROOT}/prep/game/gs/main.nut" COPYONLY)
    file(WRITE "${WORK_ROOT}/prep/openttd.cfg" "[gui]\nautosave_on_exit = true\n")
    set(PREP_FIXTURE "${WORK_ROOT}/prep/save/autosave/exit.sav")
    execute_process(COMMAND "${OPENTTD_EXECUTABLE}"
        -x
        -c "${WORK_ROOT}/prep/openttd.cfg"
        -g "${FIXTURE_FILE}"
        -snull -mnull -vnull:ticks=30000
        -d script=2
        -Q
        WORKING_DIRECTORY "${WORK_ROOT}/prep"
        RESULT_VARIABLE prep_result
        OUTPUT_VARIABLE prep_out
        ERROR_VARIABLE prep_err
    )
    if(NOT prep_result EQUAL 0 OR NOT EXISTS "${PREP_FIXTURE}")
        file(REMOVE_RECURSE "${WORK_ROOT}")
        message(FATAL_ERROR "Failed to prepare the network fixture\n--- output ---\n${prep_out}\n--- errors ---\n${prep_err}")
    endif()
    set(FIXTURE_FILE "${PREP_FIXTURE}")
endif()

find_free_port(PORT)
file(WRITE "${WORK_ROOT}/srv/openttd.cfg" "[network]\nserver_port = ${PORT}\n")
foreach(i RANGE 1 2)
    file(WRITE "${WORK_ROOT}/cli${i}/openttd.cfg" "[network]\nserver_port = ${PORT}\nclient_name = NetTestClient${i}\n")
    file(WRITE "${WORK_ROOT}/chk${i}/openttd.cfg" "[network]\nserver_port = ${PORT}\n")
    file(WRITE "${WORK_ROOT}/chk${i}/scripts/game_start.scr" "script check.log\ndump_track_access\nscript\n")
endforeach()

if(CMAKE_HOST_WIN32)
    set(LAUNCH_SERVER "${WORK_ROOT}/run_server.ps1")
    set(CLIENT_EXT ".ps1")
else()
    set(LAUNCH_SERVER "${WORK_ROOT}/run_server.sh")
    set(CLIENT_EXT ".sh")
endif()

write_launcher("${LAUNCH_SERVER}" "${OPENTTD_EXECUTABLE}" "${WORK_ROOT}/srv"
    "${WORK_ROOT}/srv/out.log" "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/pid"
    "-D" "127.0.0.1:${PORT}" "-x" "-c" "${WORK_ROOT}/srv/openttd.cfg"
    "-g" "${FIXTURE_FILE}" "-d" "script=2" "-Q")
launch_process("${LAUNCH_SERVER}" server_launch_result)
if(NOT server_launch_result EQUAL 0)
    kill_all()
    file(REMOVE_RECURSE "${WORK_ROOT}")
    message(FATAL_ERROR "Failed to start the dedicated server")
endif()

wait_for_any(listening 10000 "Listening on")
if(listening STREQUAL "")
    kill_all()
    read_logs(srv_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
    file(REMOVE_RECURSE "${WORK_ROOT}")
    message(FATAL_ERROR "Dedicated server did not start listening\n--- server ---\n${srv_log}")
endif()

if(EXPECT_TIMEOUT)
    wait_for_any(event 30000 "NET: client join timeout" "NET: ready")
    if(event STREQUAL "NET: ready")
        kill_all()
        read_logs(srv_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
        file(REMOVE_RECURSE "${WORK_ROOT}")
        message(FATAL_ERROR "Server reached ready state without a client\n--- server ---\n${srv_log}")
    endif()
    if(NOT event STREQUAL "NET: client join timeout")
        kill_all()
        read_logs(srv_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
        file(REMOVE_RECURSE "${WORK_ROOT}")
        message(FATAL_ERROR "Server did not report the client join timeout\n--- server ---\n${srv_log}")
    endif()
    kill_all()
    read_logs(srv_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
    file(REMOVE_RECURSE "${WORK_ROOT}")
    string(FIND "${srv_log}" "TA: NET: client join timeout" pos)
    if(pos EQUAL -1)
        message(FATAL_ERROR "Server timeout log is missing the expected marker\n--- server ---\n${srv_log}")
    endif()
    return()
endif()

foreach(i RANGE 1 2)
    set(LAUNCH_CLIENT "${WORK_ROOT}/run_client${i}${CLIENT_EXT}")
    write_launcher("${LAUNCH_CLIENT}" "${OPENTTD_EXECUTABLE}" "${WORK_ROOT}/cli${i}"
        "${WORK_ROOT}/cli${i}/out.log" "${WORK_ROOT}/cli${i}/err.log" "${WORK_ROOT}/cli${i}/pid"
        "-x" "-c" "${WORK_ROOT}/cli${i}/openttd.cfg" "-n" "127.0.0.1:${PORT}#0"
        "-snull" "-mnull" "-vnull:ticks=100000000,realtime" "-Q")
    launch_process("${LAUNCH_CLIENT}" client_launch_result)
    if(NOT client_launch_result EQUAL 0)
        kill_all()
        read_logs(srv_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
        file(REMOVE_RECURSE "${WORK_ROOT}")
        message(FATAL_ERROR "Failed to start test client ${i}\n--- server ---\n${srv_log}")
    endif()
endforeach()

wait_for_any(event 30000 "NET: ready" "NET: client join timeout")
if(event STREQUAL "NET: client join timeout")
    kill_all()
    read_logs(srv_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
    read_logs(cli_log
        "${WORK_ROOT}/cli1/err.log" "${WORK_ROOT}/cli1/out.log"
        "${WORK_ROOT}/cli2/err.log" "${WORK_ROOT}/cli2/out.log")
    file(REMOVE_RECURSE "${WORK_ROOT}")
    message(FATAL_ERROR "Server timed out waiting for the client to become active\n--- server ---\n${srv_log}\n--- client ---\n${cli_log}")
endif()
if(NOT event STREQUAL "NET: ready")
    kill_all()
    read_logs(srv_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
    read_logs(cli_log
        "${WORK_ROOT}/cli1/err.log" "${WORK_ROOT}/cli1/out.log"
        "${WORK_ROOT}/cli2/err.log" "${WORK_ROOT}/cli2/out.log")
    file(REMOVE_RECURSE "${WORK_ROOT}")
    message(FATAL_ERROR "Server did not reach ready state\n--- server ---\n${srv_log}\n--- client ---\n${cli_log}")
endif()

kill_pid_file("${WORK_ROOT}/srv/pid")

set(CLIENT1_SAVE "${WORK_ROOT}/cli1/save/autosave/netsave0.sav")
set(CLIENT2_SAVE "${WORK_ROOT}/cli2/save/autosave/netsave0.sav")
set(save1_found FALSE)
set(save2_found FALSE)
foreach(i RANGE 1 100)
    if(EXISTS "${CLIENT1_SAVE}")
        set(save1_found TRUE)
    endif()
    if(EXISTS "${CLIENT2_SAVE}")
        set(save2_found TRUE)
    endif()
    if(save1_found AND save2_found)
        break()
    endif()
    execute_process(COMMAND ${CMAKE_COMMAND} -E sleep 0.1 OUTPUT_QUIET ERROR_QUIET)
endforeach()
kill_pid_file("${WORK_ROOT}/cli1/pid")
kill_pid_file("${WORK_ROOT}/cli2/pid")

set(errors "")
if(NOT save1_found)
    string(APPEND errors "Client 1 did not create an emergency save\n")
endif()
if(NOT save2_found)
    string(APPEND errors "Client 2 did not create an emergency save\n")
endif()

read_logs(server_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
foreach(need
    "NET: server setup grant_a=true revoke_a=true grant_c=true"
    "NET: server train built=true moved=true"
    "TA: bankrupt post ok=true gone=true A->D=true A->A=false D->A=false D->C=false C->D=false C->A=false")
    string(FIND "${server_log}" "${need}" pos)
    if(pos EQUAL -1)
        string(APPEND errors "Server log missing: ${need}\n")
    endif()
endforeach()

read_client_state("${CLIENT1_SAVE}" "${WORK_ROOT}/chk1" client1_log)
read_client_state("${CLIENT2_SAVE}" "${WORK_ROOT}/chk2" client2_log)

string(REGEX MATCHALL "TRACK_ACCESS[^\r\n]*" server_lines "${server_log}")
list(LENGTH server_lines server_line_count)
if(server_line_count EQUAL 0)
    string(APPEND errors "Server log has no track access state lines\n")
endif()
foreach(client RANGE 1 2)
    if(client EQUAL 1)
        set(client_state "${client1_log}")
    else()
        set(client_state "${client2_log}")
    endif()
    string(REGEX MATCHALL "TRACK_ACCESS[^\r\n]*" client_lines "${client_state}")
    list(LENGTH client_lines client_line_count)
    if(NOT server_line_count EQUAL client_line_count)
        string(APPEND errors "Client ${client} state has ${client_line_count} track access lines, server has ${server_line_count}\n")
    endif()
    foreach(line IN LISTS server_lines)
        string(FIND "${client_state}" "${line}" pos)
        if(pos EQUAL -1)
            string(APPEND errors "Client ${client} state missing server line: ${line}\n")
        endif()
    endforeach()
endforeach()
string(FIND "${server_log}" "TRACK_ACCESS_VEHICLE:" vehicle_pos)
if(vehicle_pos EQUAL -1)
    string(APPEND errors "Server log missing TRACK_ACCESS_VEHICLE line\n")
endif()

if(errors)
    kill_all()
    read_logs(srv_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
    read_logs(cli_log
        "${WORK_ROOT}/cli1/err.log" "${WORK_ROOT}/cli1/out.log"
        "${WORK_ROOT}/cli2/err.log" "${WORK_ROOT}/cli2/out.log")
    file(REMOVE_RECURSE "${WORK_ROOT}")
    message(FATAL_ERROR "Network track access test failed:\n${errors}\n--- server ---\n${srv_log}\n--- clients ---\n${cli_log}\n--- client 1 state ---\n${client1_log}\n--- client 2 state ---\n${client2_log}")
endif()

file(REMOVE_RECURSE "${WORK_ROOT}")
