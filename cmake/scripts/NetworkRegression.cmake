cmake_minimum_required(VERSION 3.17)

foreach(required OPENTTD_EXECUTABLE FIXTURE_FILE WORK_ROOT)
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

function(launch_process script)
    if(CMAKE_HOST_WIN32)
        set(command powershell.exe -NoProfile -ExecutionPolicy Bypass -File "${script}")
    else()
        set(command sh "${script}")
    endif()
    execute_process(COMMAND ${command} RESULT_VARIABLE result
        OUTPUT_FILE "${script}.out" ERROR_FILE "${script}.err")
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "Failed to start process with ${script}")
    endif()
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

function(wait_for_text out text timeout_ms)
    math(EXPR iterations "${timeout_ms} / 100 + 1")
    set(found FALSE)
    foreach(i RANGE 1 ${iterations})
        read_logs(content "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
        string(FIND "${content}" "${text}" position)
        if(NOT position EQUAL -1)
            set(found TRUE)
            break()
        endif()
        execute_process(COMMAND ${CMAKE_COMMAND} -E sleep 0.1 OUTPUT_QUIET ERROR_QUIET)
    endforeach()
    set(${out} ${found} PARENT_SCOPE)
endfunction()

file(REMOVE_RECURSE "${WORK_ROOT}")
file(MAKE_DIRECTORY
    "${WORK_ROOT}/srv"
    "${WORK_ROOT}/cli"
    "${WORK_ROOT}/chk/scripts"
)

string(RANDOM LENGTH 4 ALPHABET "123456789" random_port)
set(PORT "4${random_port}")
set(CONFIG_TEXT "[network]\nserver_port = ${PORT}\nclient_name = NetTestClient\n")
foreach(dir srv cli chk)
    file(WRITE "${WORK_ROOT}/${dir}/openttd.cfg" "${CONFIG_TEXT}")
endforeach()
file(WRITE "${WORK_ROOT}/chk/scripts/game_start.scr" "script check.log\ndump_track_access\nscript\n")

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
    "-g" "${FIXTURE_FILE}" "-d" "script=2" "-Q")
launch_process("${LAUNCH_SERVER}")

wait_for_text(listening "Listening on" 10000)
if(NOT listening)
    kill_pid_file("${WORK_ROOT}/srv/pid")
    file(REMOVE_RECURSE "${WORK_ROOT}")
    message(FATAL_ERROR "Dedicated server did not start listening")
endif()

write_launcher("${LAUNCH_CLIENT}" "${OPENTTD_EXECUTABLE}" "${WORK_ROOT}/cli"
    "${WORK_ROOT}/cli/out.log" "${WORK_ROOT}/cli/err.log" "${WORK_ROOT}/cli/pid"
    "-x" "-c" "${WORK_ROOT}/cli/openttd.cfg" "-n" "127.0.0.1:${PORT}#0"
    "-snull" "-mnull" "-vnull:ticks=100000000,realtime" "-Q")
launch_process("${LAUNCH_CLIENT}")

wait_for_text(ready "NET: ready" 30000)
if(NOT ready)
    kill_pid_file("${WORK_ROOT}/srv/pid")
    kill_pid_file("${WORK_ROOT}/cli/pid")
    read_logs(srv_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
    read_logs(cli_log "${WORK_ROOT}/cli/err.log" "${WORK_ROOT}/cli/out.log")
    file(REMOVE_RECURSE "${WORK_ROOT}")
    message(FATAL_ERROR "Server did not reach ready state\n--- server ---\n${srv_log}\n--- client ---\n${cli_log}")
endif()

kill_pid_file("${WORK_ROOT}/srv/pid")

set(CLIENT_SAVE "${WORK_ROOT}/cli/save/autosave/netsave0.sav")
set(save_found FALSE)
foreach(i RANGE 1 100)
    if(EXISTS "${CLIENT_SAVE}")
        set(save_found TRUE)
        break()
    endif()
    execute_process(COMMAND ${CMAKE_COMMAND} -E sleep 0.1 OUTPUT_QUIET ERROR_QUIET)
endforeach()
kill_pid_file("${WORK_ROOT}/cli/pid")

set(errors "")
if(NOT save_found)
    string(APPEND errors "Client did not create an emergency save\n")
endif()

read_logs(server_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
foreach(need
    "NET: server setup grant_a=true revoke_a=true grant_c=true"
    "NET: server train built=true moved=true")
    string(FIND "${server_log}" "${need}" pos)
    if(pos EQUAL -1)
        string(APPEND errors "Server log missing: ${need}\n")
    endif()
endforeach()

if(save_found)
    execute_process(COMMAND "${OPENTTD_EXECUTABLE}"
        -c "${WORK_ROOT}/chk/openttd.cfg"
        -g "${CLIENT_SAVE}"
        -snull -mnull -vnull:ticks=20 -Q
        WORKING_DIRECTORY "${WORK_ROOT}/chk"
    )
    if(EXISTS "${WORK_ROOT}/chk/check.log")
        file(READ "${WORK_ROOT}/chk/check.log" client_log)
    else()
        set(client_log "")
    endif()
else()
    set(client_log "")
endif()

foreach(line
    "TRACK_ACCESS: grant 1 -> 0 = 0"
    "TRACK_ACCESS: grant 1 -> 2 = 1"
    "TRACK_ACCESS_VEHICLE: owner=2 depot=0 loc=12805 orders=2")
    string(FIND "${server_log}" "${line}" pos)
    if(pos EQUAL -1)
        string(APPEND errors "Server log missing expected line: ${line}\n")
    endif()
    string(FIND "${client_log}" "${line}" pos)
    if(pos EQUAL -1)
        string(APPEND errors "Client state missing expected line: ${line}\n")
    endif()
endforeach()

if(errors)
    read_logs(srv_log "${WORK_ROOT}/srv/err.log" "${WORK_ROOT}/srv/out.log")
    read_logs(cli_log "${WORK_ROOT}/cli/err.log" "${WORK_ROOT}/cli/out.log")
    file(REMOVE_RECURSE "${WORK_ROOT}")
    message(FATAL_ERROR "Network track access test failed:\n${errors}\n--- server ---\n${srv_log}\n--- client ---\n${cli_log}\n--- client state ---\n${client_log}")
endif()

file(REMOVE_RECURSE "${WORK_ROOT}")
