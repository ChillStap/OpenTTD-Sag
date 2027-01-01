include(CreateRegression)
add_custom_target(regression_track_access_ai_files
    COMMAND ${CMAKE_COMMAND} -E copy_directory ${CMAKE_CURRENT_SOURCE_DIR}/ai/taai1 ${CMAKE_BINARY_DIR}/ai/taai1
    COMMAND ${CMAKE_COMMAND} -E copy_directory ${CMAKE_CURRENT_SOURCE_DIR}/ai/taai2 ${CMAKE_BINARY_DIR}/ai/taai2
    COMMAND ${CMAKE_COMMAND} -E copy_directory ${CMAKE_CURRENT_SOURCE_DIR}/ai/taai3 ${CMAKE_BINARY_DIR}/ai/taai3
)
add_dependencies(regression_files regression_track_access_ai_files)
create_regression("game"
    ${CMAKE_CURRENT_SOURCE_DIR}/info.nut
    ${CMAKE_CURRENT_SOURCE_DIR}/main.nut
    ${CMAKE_CURRENT_SOURCE_DIR}/result.txt
    ${CMAKE_CURRENT_SOURCE_DIR}/test.sav
)

set(TRACK_ACCESS_NETWORK_COMMAND
    ${CMAKE_COMMAND}
    -DOPENTTD_EXECUTABLE=$<TARGET_FILE:openttd>
    -DFIXTURE_FILE=${CMAKE_BINARY_DIR}/game/track_access/test.sav
    -DWORK_ROOT=${CMAKE_BINARY_DIR}/regression_track_access_network
    -DFIXTURE_CACHE_DIR=${CMAKE_BINARY_DIR}/regression_track_access_fixture
    -P "${CMAKE_SOURCE_DIR}/cmake/scripts/NetworkRegression.cmake"
)

add_test(NAME regression_track_access_network
    COMMAND ${TRACK_ACCESS_NETWORK_COMMAND}
    WORKING_DIRECTORY ${CMAKE_BINARY_DIR}
)
set_tests_properties(regression_track_access_network PROPERTIES RUN_SERIAL TRUE)

add_custom_target(regression_track_access_network
    COMMAND ${TRACK_ACCESS_NETWORK_COMMAND}
    DEPENDS openttd regression_track_access_files
    WORKING_DIRECTORY ${CMAKE_BINARY_DIR}
    COMMENT "Running network regression test track_access"
)
add_dependencies(regression regression_track_access_network)

set(TRACK_ACCESS_NETWORK_TIMEOUT_COMMAND
    ${CMAKE_COMMAND}
    -DOPENTTD_EXECUTABLE=$<TARGET_FILE:openttd>
    -DFIXTURE_FILE=${CMAKE_BINARY_DIR}/game/track_access/test.sav
    -DWORK_ROOT=${CMAKE_BINARY_DIR}/regression_track_access_network_timeout
    -DEXPECT_TIMEOUT=ON
    -P "${CMAKE_SOURCE_DIR}/cmake/scripts/NetworkRegression.cmake"
)

add_test(NAME regression_track_access_network_timeout
    COMMAND ${TRACK_ACCESS_NETWORK_TIMEOUT_COMMAND}
    WORKING_DIRECTORY ${CMAKE_BINARY_DIR}
)
set_tests_properties(regression_track_access_network_timeout PROPERTIES RUN_SERIAL TRUE)
