cmake_minimum_required(VERSION 3.14)
set(PROJECT_NAME "miyori_windows")
project(${PROJECT_NAME} LANGUAGES CXX)
cmake_policy(VERSION 3.14...3.25)

# This value is used when generating builds using this plugin, so it must
# not be changed.
set(PLUGIN_NAME "miyori_windows_plugin")

add_library(${PLUGIN_NAME} SHARED
  "include/miyori_windows/miyori_windows_plugin_c_api.h"
  "miyori_windows_plugin.cpp"
  "reel_media.cpp"
  "reel_media.h"
  "reel_plan.cpp"
  "reel_plan.h"
  "reel_player.cpp"
  "reel_player.h"
  "store.cpp"
  "store.h"
  "video_files.cpp"
  "video_files.h"
)
apply_standard_settings(${PLUGIN_NAME})
set_target_properties(${PLUGIN_NAME} PROPERTIES CXX_VISIBILITY_PRESET hidden)
target_compile_definitions(${PLUGIN_NAME} PRIVATE FLUTTER_PLUGIN_IMPL NOMINMAX)
target_compile_features(${PLUGIN_NAME} PRIVATE cxx_std_20)
target_compile_options(${PLUGIN_NAME} PRIVATE /utf-8)
target_include_directories(${PLUGIN_NAME} INTERFACE
  "${CMAKE_CURRENT_SOURCE_DIR}/include")
# Parts of Windows; nothing is shipped with the plugin.
target_link_libraries(${PLUGIN_NAME} PRIVATE flutter flutter_wrapper_plugin
  d3d11 dxgi mf mfplat mfreadwrite mfuuid windowscodecs shlwapi propsys
  shell32 ole32 oleaut32 user32 windowsapp)

set(miyori_windows_bundled_libraries "" PARENT_SCOPE)
