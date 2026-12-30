set(COMPANY_SHARES_SAVE_LOAD_COMMAND
    ${CMAKE_COMMAND}
    -DOPENTTD_EXECUTABLE=$<TARGET_FILE:openttd>
    -DWORK_ROOT=${CMAKE_BINARY_DIR}/regression_company_shares_save
    -DOLD_FIXTURE=${CMAKE_CURRENT_SOURCE_DIR}/test.sav
    -DINFO_NUT=${CMAKE_CURRENT_SOURCE_DIR}/info.nut
    -DPREPARE_NUT=${CMAKE_CURRENT_SOURCE_DIR}/prepare.nut
    -P "${CMAKE_SOURCE_DIR}/cmake/scripts/SaveLoadCompanyShares.cmake"
)

add_test(NAME regression_company_shares_save_load
    COMMAND ${COMPANY_SHARES_SAVE_LOAD_COMMAND}
    WORKING_DIRECTORY ${CMAKE_BINARY_DIR}
)
set_tests_properties(regression_company_shares_save_load PROPERTIES RUN_SERIAL TRUE)

set(COMPANY_SHARES_NETWORK_COMMAND
    ${CMAKE_COMMAND}
    -DOPENTTD_EXECUTABLE=$<TARGET_FILE:openttd>
    -DFIXTURE_FILE=${CMAKE_CURRENT_SOURCE_DIR}/test.sav
    -DWORK_ROOT=${CMAKE_BINARY_DIR}/regression_company_shares_network
    -DINFO_NUT=${CMAKE_CURRENT_SOURCE_DIR}/info.nut
    -DMAIN_NUT=${CMAKE_CURRENT_SOURCE_DIR}/main.nut
    -DPREPARE_NUT=${CMAKE_CURRENT_SOURCE_DIR}/prepare.nut
    -P "${CMAKE_SOURCE_DIR}/cmake/scripts/NetworkCompanyShares.cmake"
)

add_test(NAME regression_company_shares_network
    COMMAND ${COMPANY_SHARES_NETWORK_COMMAND}
    WORKING_DIRECTORY ${CMAKE_BINARY_DIR}
)
set_tests_properties(regression_company_shares_network PROPERTIES RUN_SERIAL TRUE TIMEOUT 240)
