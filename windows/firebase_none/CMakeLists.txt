# Stands in for firebase_core on Windows (see ../CMakeLists.txt).
cmake_minimum_required(VERSION 3.14)
project(firebase_none LANGUAGES CXX)
add_library(firebase_core_plugin SHARED firebase_none.cpp
  include/firebase_core/firebase_core_plugin_c_api.h)
apply_standard_settings(firebase_core_plugin)
target_compile_definitions(firebase_core_plugin PRIVATE FLUTTER_PLUGIN_IMPL)
target_include_directories(firebase_core_plugin PUBLIC
  "${CMAKE_CURRENT_SOURCE_DIR}/include")
target_link_libraries(firebase_core_plugin PRIVATE flutter)
set(firebase_core_bundled_libraries "" PARENT_SCOPE)
