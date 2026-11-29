cmake_minimum_required(VERSION 3.22)
add_subdirectory("${CMAKE_CURRENT_SOURCE_DIR}/.." "${CMAKE_CURRENT_BINARY_DIR}/native")
set(kikoflu_asr_bundled_libraries "$<TARGET_FILE:kikoflu_asr>" PARENT_SCOPE)
# Flutter's cached install prefix contains a generator expression. Relative
# destinations concatenate it at install time, when it is no longer evaluated.
# Use the app target directly so Debug/Profile/Release each receive the notices.
install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/../WHISPER-LICENSE"
  DESTINATION "$<TARGET_FILE_DIR:${BINARY_NAME}>/licenses/whisper.cpp"
  RENAME LICENSE COMPONENT Runtime)
install(DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/../licenses/"
  DESTINATION "$<TARGET_FILE_DIR:${BINARY_NAME}>/licenses/kikoflu-asr"
  COMPONENT Runtime)
