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
