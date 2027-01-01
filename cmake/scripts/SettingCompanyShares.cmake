cmake_minimum_required(VERSION 3.17)

foreach(required OPENTTD_EXECUTABLE WORK_ROOT FIXTURE_FILE INFO_NUT PREPARE_NUT)
    if(NOT DEFINED ${required})
        message(FATAL_ERROR "Missing ${required}")
    endif()
endforeach()

string(REPLACE "\\" "/" OPENTTD_EXECUTABLE "${OPENTTD_EXECUTABLE}")

function(expect_text file text context)
    if(NOT EXISTS "${file}")
        message(FATAL_ERROR "${context}: missing log ${file}")
    endif()
    file(READ "${file}" content)
    string(FIND "${content}" "${text}" pos)
    if(pos EQUAL -1)
        message(FATAL_ERROR "${context}: missing '${text}' in ${file}\n--- log ---\n${content}")
    endif()
endfunction()

function(reject_text file text context)
    if(NOT EXISTS "${file}")
        message(FATAL_ERROR "${context}: missing log ${file}")
    endif()
    file(READ "${file}" content)
    string(FIND "${content}" "${text}" pos)
    if(NOT pos EQUAL -1)
        message(FATAL_ERROR "${context}: unexpected '${text}' in ${file}\n--- log ---\n${content}")
    endif()
endfunction()

file(REMOVE_RECURSE "${WORK_ROOT}")
file(MAKE_DIRECTORY "${WORK_ROOT}/game/gs" "${WORK_ROOT}/scripts")
configure_file("${FIXTURE_FILE}" "${WORK_ROOT}/fixture.sav" COPYONLY)
configure_file("${INFO_NUT}" "${WORK_ROOT}/game/gs/info.nut" COPYONLY)
configure_file("${PREPARE_NUT}" "${WORK_ROOT}/game/gs/main.nut" COPYONLY)
file(WRITE "${WORK_ROOT}/openttd.cfg" "[gui]\nautosave_on_exit = false\n")

# Buy a controlling share in company 2 as company 4, then act as company 2.
file(WRITE "${WORK_ROOT}/scripts/game_start.scr"
    "script step1.log\n"
    "buy_shares 2 51\n"
    "schedule in-ticks 40 scripts/act.scr\n"
    "script\n")
file(WRITE "${WORK_ROOT}/scripts/act.scr"
    "script step2.log\n"
    "act_as 2\n"
    "setting economy.company_shares false\n"
    "schedule in-ticks 1 scripts/after_off.scr\n"
    "script\n")

# On the next tick acting must stop. While the setting is off, acting cannot start.
# Turn the setting on again and check that acting works again.
file(WRITE "${WORK_ROOT}/scripts/after_off.scr"
    "script step3.log\n"
    "stop_acting\n"
    "act_as 2\n"
    "dump_shares\n"
    "setting economy.company_shares true\n"
    "setting economy.company_shares\n"
    "act_as 2\n"
    "schedule in-ticks 5 scripts/after_on.scr\n"
    "script\n")
file(WRITE "${WORK_ROOT}/scripts/after_on.scr"
    "script step4.log\n"
    "stop_acting\n"
    "exit\n")

execute_process(COMMAND "${OPENTTD_EXECUTABLE}"
    -x
    -c openttd.cfg
    -g fixture.sav
    -snull
    -mnull
    -vnull:ticks=5000
    -d script=2
    -Q
    WORKING_DIRECTORY "${WORK_ROOT}"
    RESULT_VARIABLE result
    OUTPUT_VARIABLE out
    ERROR_VARIABLE err
)
if(NOT result EQUAL 0)
    message(FATAL_ERROR "OpenTTD failed in ${WORK_ROOT} (exit ${result})\n--- output ---\n${out}\n--- errors ---\n${err}")
endif()

expect_text("${WORK_ROOT}/step2.log" "Now acting as company #2." "acting before setting off")

# Acting stops on the next tick, so stop_acting finds no acting session.
expect_text("${WORK_ROOT}/step3.log" "Not acting as another company." "acting stops on next tick")
reject_text("${WORK_ROOT}/step3.log" "Stopped acting as another company." "acting stops on next tick")

# Control has no effect and acting cannot start while the setting is off.
expect_text("${WORK_ROOT}/step3.log" "Cannot act as company #2: you do not control it." "acting blocked while setting off")
expect_text("${WORK_ROOT}/step3.log" "SHARES_CAPITAL: company=1 capital=51" "share records stay while setting off")
expect_text("${WORK_ROOT}/step3.log" "SHARES_OWNER: company=1 owner=3 count=51" "share records stay while setting off")
expect_text("${WORK_ROOT}/step3.log" "SHARES_CONTROL: company=1 controller=-1" "control has no effect while setting off")

# Turning the setting on again makes acting work again.
expect_text("${WORK_ROOT}/step3.log" "Current value for 'economy.company_shares' is 'true'" "setting on again")
expect_text("${WORK_ROOT}/step3.log" "Now acting as company #2." "acting works again after setting on")
expect_text("${WORK_ROOT}/step4.log" "Stopped acting as another company." "acting stays active after setting on")

file(REMOVE_RECURSE "${WORK_ROOT}")
