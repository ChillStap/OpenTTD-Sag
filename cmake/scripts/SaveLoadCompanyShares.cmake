cmake_minimum_required(VERSION 3.17)

foreach(required OPENTTD_EXECUTABLE WORK_ROOT OLD_FIXTURE INFO_NUT PREPARE_NUT)
    if(NOT DEFINED ${required})
        message(FATAL_ERROR "Missing ${required}")
    endif()
endforeach()

string(REPLACE "\\" "/" OPENTTD_EXECUTABLE "${OPENTTD_EXECUTABLE}")

function(copy_fixture src dst)
    configure_file("${src}" "${dst}" COPYONLY)
endfunction()

function(run_openttd workdir)
    execute_process(COMMAND "${OPENTTD_EXECUTABLE}"
        -x
        -c openttd.cfg
        -g fixture.sav
        -snull
        -mnull
        -vnull:ticks=${ARGV1}
        -d script=2
        -Q
        WORKING_DIRECTORY "${workdir}"
        RESULT_VARIABLE result
        OUTPUT_VARIABLE out
        ERROR_VARIABLE err
    )
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "OpenTTD failed in ${workdir} (exit ${result})\n--- output ---\n${out}\n--- errors ---\n${err}")
    endif()
endfunction()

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

file(REMOVE_RECURSE "${WORK_ROOT}")
file(MAKE_DIRECTORY
    "${WORK_ROOT}/prep/scripts"
    "${WORK_ROOT}/verify/scripts"
    "${WORK_ROOT}/old/scripts"
)

# Both runs start from the old fixture, which uses the TrackAccess GameScript slot.
# Company #4 is the human company in that fixture.
foreach(dir prep verify old)
    file(MAKE_DIRECTORY "${WORK_ROOT}/${dir}/game/gs")
    copy_fixture("${OLD_FIXTURE}" "${WORK_ROOT}/${dir}/fixture.sav")
    copy_fixture("${INFO_NUT}" "${WORK_ROOT}/${dir}/game/gs/info.nut")
    copy_fixture("${PREPARE_NUT}" "${WORK_ROOT}/${dir}/game/gs/main.nut")
    file(WRITE "${WORK_ROOT}/${dir}/openttd.cfg" "[gui]\nautosave_on_exit = false\n")
endforeach()

# Buy shares as company #4, wait for one monthly dividend, and save in the new format.
file(WRITE "${WORK_ROOT}/prep/openttd.cfg" "[gui]\nautosave_on_exit = true\n")
file(WRITE "${WORK_ROOT}/prep/scripts/game_start.scr"
    "script pre.log\nbuy_shares 2 51\ndump_shares\nschedule on-next-calendar-month scripts/after_month.scr\nscript\n")
file(WRITE "${WORK_ROOT}/prep/scripts/after_month.scr" "exit\n")
run_openttd("${WORK_ROOT}/prep" 3000)

if(NOT EXISTS "${WORK_ROOT}/prep/save/autosave/exit.sav")
    message(FATAL_ERROR "New-format save was not written by the preparation run")
endif()
expect_text("${WORK_ROOT}/prep/pre.log" "SHARES: company=1 unowned=24 price=1" "prepared save")
expect_text("${WORK_ROOT}/prep/pre.log" "SHARES_CAPITAL: company=1 capital=51" "prepared save")
expect_text("${WORK_ROOT}/prep/pre.log" "SHARES_OWNER: company=1 owner=3 count=51" "prepared save")
expect_text("${WORK_ROOT}/prep/pre.log" "SHARES_CONTROL: company=1 controller=3" "prepared save")
expect_text("${WORK_ROOT}/prep/pre.log" "SHARES_FINANCE: company=1 trading=-51 dividends=0" "prepared save")
expect_text("${WORK_ROOT}/prep/pre.log" "SHARES_FINANCE: company=3 trading=51 dividends=0" "prepared save")

# Load the new-format save and check share ownership, money and finance were persisted.
copy_fixture("${WORK_ROOT}/prep/save/autosave/exit.sav" "${WORK_ROOT}/verify/fixture.sav")
file(WRITE "${WORK_ROOT}/verify/scripts/game_start.scr" "script verify.log\ndump_shares\nscript\n")
run_openttd("${WORK_ROOT}/verify" 100)
expect_text("${WORK_ROOT}/verify/verify.log" "SHARES: company=1 unowned=24 price=1" "loaded new save")
expect_text("${WORK_ROOT}/verify/verify.log" "SHARES_CAPITAL: company=1 capital=51" "loaded new save")
expect_text("${WORK_ROOT}/verify/verify.log" "SHARES_OWNER: company=1 owner=3 count=51" "loaded new save")
expect_text("${WORK_ROOT}/verify/verify.log" "SHARES_CONTROL: company=1 controller=3" "loaded new save")
expect_text("${WORK_ROOT}/verify/verify.log" "SHARES_FINANCE: company=1 trading=-51 dividends=51" "loaded new save")
expect_text("${WORK_ROOT}/verify/verify.log" "SHARES_FINANCE: company=3 trading=51 dividends=-51" "loaded new save")

# Load the new save with the setting off. Share records stay, but have no effect.
file(MAKE_DIRECTORY
    "${WORK_ROOT}/off/scripts"
    "${WORK_ROOT}/resume/scripts"
)
foreach(dir off resume)
    file(MAKE_DIRECTORY "${WORK_ROOT}/${dir}/game/gs")
    copy_fixture("${INFO_NUT}" "${WORK_ROOT}/${dir}/game/gs/info.nut")
    copy_fixture("${PREPARE_NUT}" "${WORK_ROOT}/${dir}/game/gs/main.nut")
    file(WRITE "${WORK_ROOT}/${dir}/openttd.cfg" "[gui]\nautosave_on_exit = false\n")
endforeach()
copy_fixture("${WORK_ROOT}/prep/save/autosave/exit.sav" "${WORK_ROOT}/off/fixture.sav")

# Turn the setting off, check that trades fail, and save while it is off.
file(WRITE "${WORK_ROOT}/off/openttd.cfg" "[gui]\nautosave_on_exit = true\n")
file(WRITE "${WORK_ROOT}/off/scripts/game_start.scr"
    "script off.log\nsetting economy.company_shares false\nsetting economy.company_shares\ndump_shares\nbuy_shares 2 1\nsell_shares 2 1\nschedule in-ticks 50 scripts/after.scr\nscript\n")
file(WRITE "${WORK_ROOT}/off/scripts/after.scr"
    "script off_after.log\ndump_shares\nact_as 2\nexit\n")
run_openttd("${WORK_ROOT}/off" 1000)
expect_text("${WORK_ROOT}/off/off.log" "Current value for 'economy.company_shares' is 'false'" "setting off")
expect_text("${WORK_ROOT}/off/off.log" "SHARES: company=1 unowned=24 price=1" "setting off")
expect_text("${WORK_ROOT}/off/off.log" "SHARES_CAPITAL: company=1 capital=51" "setting off")
expect_text("${WORK_ROOT}/off/off.log" "SHARES_OWNER: company=1 owner=3 count=51" "setting off")
expect_text("${WORK_ROOT}/off/off.log" "SHARES_CONTROL: company=1 controller=-1" "setting off")
expect_text("${WORK_ROOT}/off/off.log" "SHARES_FINANCE: company=1 trading=-51 dividends=51" "setting off")
expect_text("${WORK_ROOT}/off/off.log" "SHARES_FINANCE: company=3 trading=51 dividends=-51" "setting off")
expect_text("${WORK_ROOT}/off/off_after.log" "SHARES: company=1 unowned=24 price=1" "failed trades while setting off")
expect_text("${WORK_ROOT}/off/off_after.log" "SHARES_CAPITAL: company=1 capital=51" "failed trades while setting off")
expect_text("${WORK_ROOT}/off/off_after.log" "SHARES_OWNER: company=1 owner=3 count=51" "failed trades while setting off")
expect_text("${WORK_ROOT}/off/off_after.log" "SHARES_CONTROL: company=1 controller=-1" "failed trades while setting off")
expect_text("${WORK_ROOT}/off/off_after.log" "Cannot act as company #2: you do not control it." "acting blocked while setting off")
if(NOT EXISTS "${WORK_ROOT}/off/save/autosave/exit.sav")
    message(FATAL_ERROR "Save with the setting off was not written")
endif()

# Load the save that was written with the setting off, then turn the setting on.
copy_fixture("${WORK_ROOT}/off/save/autosave/exit.sav" "${WORK_ROOT}/resume/fixture.sav")
file(WRITE "${WORK_ROOT}/resume/scripts/game_start.scr"
    "script resume.log\nsetting economy.company_shares\ndump_shares\nsetting economy.company_shares true\nsetting economy.company_shares\ndump_shares\nact_as 2\nstop_acting\nsell_shares 2 1\nschedule in-ticks 50 scripts/after.scr\nscript\n")
file(WRITE "${WORK_ROOT}/resume/scripts/after.scr"
    "script resume_after.log\ndump_shares\nexit\n")
run_openttd("${WORK_ROOT}/resume" 1000)
expect_text("${WORK_ROOT}/resume/resume.log" "Current value for 'economy.company_shares' is 'false'" "loaded save with setting off")
expect_text("${WORK_ROOT}/resume/resume.log" "SHARES_OWNER: company=1 owner=3 count=51" "loaded save with setting off")
expect_text("${WORK_ROOT}/resume/resume.log" "SHARES_CAPITAL: company=1 capital=51" "loaded save with setting off")
expect_text("${WORK_ROOT}/resume/resume.log" "SHARES_CONTROL: company=1 controller=-1" "loaded save with setting off")
expect_text("${WORK_ROOT}/resume/resume.log" "Current value for 'economy.company_shares' is 'true'" "setting on after load")
expect_text("${WORK_ROOT}/resume/resume.log" "SHARES_CONTROL: company=1 controller=3" "setting on after load")
expect_text("${WORK_ROOT}/resume/resume.log" "Now acting as company #2." "acting after setting on")
expect_text("${WORK_ROOT}/resume/resume_after.log" "SHARES: company=1 unowned=25" "trade after setting on")
expect_text("${WORK_ROOT}/resume/resume_after.log" "SHARES_CAPITAL: company=1 capital=50" "trade after setting on")
expect_text("${WORK_ROOT}/resume/resume_after.log" "SHARES_OWNER: company=1 owner=3 count=50" "trade after setting on")
expect_text("${WORK_ROOT}/resume/resume_after.log" "SHARES_CONTROL: company=1 controller=-1" "trade after setting on")
expect_text("${WORK_ROOT}/resume/resume_after.log" "SHARES_FINANCE: company=1 trading=-50 dividends=51" "trade after setting on")
expect_text("${WORK_ROOT}/resume/resume_after.log" "SHARES_FINANCE: company=3 trading=50 dividends=-51" "trade after setting on")

# Load the old-format save without share data. All shares must be unowned.
file(WRITE "${WORK_ROOT}/old/scripts/game_start.scr" "script old.log\ndump_shares\nscript\n")
run_openttd("${WORK_ROOT}/old" 100)
foreach(company RANGE 0 3)
    expect_text("${WORK_ROOT}/old/old.log" "SHARES: company=${company} unowned=75 price=1" "loaded old save")
    expect_text("${WORK_ROOT}/old/old.log" "SHARES_CAPITAL: company=${company} capital=0" "loaded old save")
    expect_text("${WORK_ROOT}/old/old.log" "SHARES_CONTROL: company=${company} controller=-1" "loaded old save")
endforeach()
file(READ "${WORK_ROOT}/old/old.log" old_log)
string(FIND "${old_log}" "SHARES_OWNER:" owner_pos)
if(NOT owner_pos EQUAL -1)
    message(FATAL_ERROR "Old save should not have share owners\n--- log ---\n${old_log}")
endif()

file(REMOVE_RECURSE "${WORK_ROOT}")
