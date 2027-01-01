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

# Open the track access window of company #4 (the player company). Company #4
# grants access to companies #1, #2 and #3, revokes company #2, and turns the
# track access setting off. The window must refresh after each change, scroll
# when it has more than 7 rows, and show the disabled note with no rent.
file(WRITE "${WORK_ROOT}/scripts/game_start.scr"
    "script ui.log\n"
    "setting economy.track_access true\n"
    "track_access_ui click 4 view\n"
    "track_access_ui dump 4\n"
    "track_access_ui click 1 toggle\n"
    "schedule in-ticks 30 scripts/s1.scr\n"
    "script\n")
file(WRITE "${WORK_ROOT}/scripts/s1.scr"
    "script ui1.log\n"
    "track_access_ui dump 4\n"
    "track_access_ui click 2 toggle\n"
    "track_access_ui click 3 toggle\n"
    "schedule in-ticks 30 scripts/s2.scr\n"
    "script\n")
file(WRITE "${WORK_ROOT}/scripts/s2.scr"
    "script ui2.log\n"
    "track_access_ui dump 4\n"
    "track_access_ui scroll 4 bottom\n"
    "track_access_ui dump 4\n"
    "schedule in-ticks 10 scripts/s3.scr\n"
    "script\n")
file(WRITE "${WORK_ROOT}/scripts/s3.scr"
    "script ui3.log\n"
    "track_access_ui scroll 4 top\n"
    "track_access_ui click 2 toggle\n"
    "schedule in-ticks 30 scripts/s4.scr\n"
    "script\n")
file(WRITE "${WORK_ROOT}/scripts/s4.scr"
    "script ui4.log\n"
    "track_access_ui dump 4\n"
    "setting economy.track_access false\n"
    "schedule in-ticks 5 scripts/s5.scr\n"
    "script\n")
file(WRITE "${WORK_ROOT}/scripts/s5.scr"
    "script ui5.log\n"
    "track_access_ui dump 4\n"
    "track_access_ui scroll 4 bottom\n"
    "track_access_ui dump 4\n"
    "exit\n")

execute_process(COMMAND ${CMAKE_COMMAND} -E env OPENTTD_TEST_TRACK_ACCESS_UI=1
    "${OPENTTD_EXECUTABLE}"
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

# The window opens with no grants and 7 visible rows.
expect_text("${WORK_ROOT}/ui.log" "TRACK_ACCESS_UI: clicked company=3 action=view" "open track access window")
expect_text("${WORK_ROOT}/ui.log" "TRACK_ACCESS_UI: company=3 caption=\"Track access of Unnamed\" count=6 capacity=7 position=0" "open track access window")
expect_text("${WORK_ROOT}/ui.log" "TRACK_ACCESS_UI_ROW: Companies allowed on this track:" "open track access window")
expect_text("${WORK_ROOT}/ui.log" "TRACK_ACCESS_UI_ROW: Monthly rent received: £0" "open track access window")
expect_text("${WORK_ROOT}/ui.log" "TRACK_ACCESS_UI_ROW: Monthly rent paid: £0" "open track access window")

# The open window refreshes after the first grant.
expect_text("${WORK_ROOT}/ui1.log" "TRACK_ACCESS_UI: company=3 caption=\"Track access of Unnamed\" count=6 capacity=7 position=0" "grant refresh")
expect_text("${WORK_ROOT}/ui1.log" "TRACK_ACCESS_UI_ROW: Monthly rent received: £1,000" "grant refresh")
reject_text("${WORK_ROOT}/ui1.log" "TRACK_ACCESS_UI_ROW: Monthly rent received: £0" "grant refresh")

# After three grants the list has 8 rows and scrolls; the bottom row is the rent paid.
expect_text("${WORK_ROOT}/ui2.log" "TRACK_ACCESS_UI: company=3 caption=\"Track access of Unnamed\" count=8 capacity=7 position=0" "three grants refresh")
expect_text("${WORK_ROOT}/ui2.log" "TRACK_ACCESS_UI_ROW: Monthly rent received: £3,000" "three grants refresh")
expect_text("${WORK_ROOT}/ui2.log" "TRACK_ACCESS_UI: scrolled company=3 position=1" "scroll to bottom")
expect_text("${WORK_ROOT}/ui2.log" "TRACK_ACCESS_UI: company=3 caption=\"Track access of Unnamed\" count=8 capacity=7 position=1" "scroll to bottom")
expect_text("${WORK_ROOT}/ui2.log" "TRACK_ACCESS_UI_ROW: Monthly rent paid: £0" "scroll to bottom")
reject_text("${WORK_ROOT}/ui2.log" "Track access is turned off in the settings" "scroll to bottom")

# Revoking one grant refreshes the list and rent.
expect_text("${WORK_ROOT}/ui4.log" "TRACK_ACCESS_UI: company=3 caption=\"Track access of Unnamed\" count=7 capacity=7 position=0" "revoke refresh")
expect_text("${WORK_ROOT}/ui4.log" "TRACK_ACCESS_UI_ROW: Monthly rent received: £2,000" "revoke refresh")
reject_text("${WORK_ROOT}/ui4.log" "TRACK_ACCESS_UI_ROW: Monthly rent received: £3,000" "revoke refresh")

# Turning track access off keeps the grants listed, shows the note and charges no rent.
expect_text("${WORK_ROOT}/ui5.log" "TRACK_ACCESS_UI: company=3 caption=\"Track access of Unnamed\" count=8 capacity=7 position=0" "setting off refresh")
expect_text("${WORK_ROOT}/ui5.log" "TRACK_ACCESS_UI_ROW: Monthly rent received: £0" "setting off refresh")
expect_text("${WORK_ROOT}/ui5.log" "TRACK_ACCESS_UI_ROW: Monthly rent paid: £0" "setting off refresh")
expect_text("${WORK_ROOT}/ui5.log" "TRACK_ACCESS_UI: scrolled company=3 position=1" "setting off note")
expect_text("${WORK_ROOT}/ui5.log" "TRACK_ACCESS_UI_ROW: Track access is turned off in the settings" "setting off note")

file(REMOVE_RECURSE "${WORK_ROOT}")
