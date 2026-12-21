cmake_minimum_required(VERSION 3.5.0)
project(AudioPatchMedia)

set(NATIVERENDER_ROOT_PATH ${CMAKE_CURRENT_SOURCE_DIR})

add_library(audiopatch_media SHARED
  napi_init.cpp
  pcm_media.cpp
)

target_include_directories(audiopatch_media PRIVATE ${NATIVERENDER_ROOT_PATH})

target_link_libraries(audiopatch_media PUBLIC
  libace_napi.z.so
  libnative_media_core.so
  libnative_media_codecbase.so
  libnative_media_avsource.so
  libnative_media_avdemuxer.so
  libnative_media_acodec.so
  libhilog_ndk.z.so
)
