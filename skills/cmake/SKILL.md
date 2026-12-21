---
name: cmake
description: CMake 작업에 빌드 컨벤션을 적용한다. CMakeLists.txt나 .cmake 파일이나 빌드 스크립트를 작성하거나 수정할 때, 타깃이나 의존 라이브러리나 컴파일 옵션이나 시험 타깃이나 새니타이저나 퍼징이나 버전 정보 구성을 추가할 때 반드시 사용한다.
---

### CMake
- 버전: `cmake_minimum_required(VERSION 3.16)`
- 생성기는 Ninja, 기본 구성은 `Release`를 사용하라
- 소스 디렉터리 밖에서 빌드하라: `build/`
- 타깃 기반 명령만 사용하라: `target_include_directories`, `target_link_libraries`, `target_compile_options`
- 전역 명령을 사용하지 마라: `include_directories`, `link_libraries`, `add_definitions`
- 프로젝트 헤더를 `"core/MessageBus.h"`처럼 `src` 기준 경로로 include할 수 있도록 `src`를 include 경로로 지정하라
- 소스 파일을 `file(GLOB ...)`로 수집하지 말고 명시적으로 나열하라
- 공개 의존성은 `PUBLIC`, 내부 의존성은 `PRIVATE`으로 구분하라
- 경고는 오류로 취급하라: MSVC `/W4 /WX`, GCC와 Clang `-Wall -Wextra -Wpedantic -Werror`
- MSVC에서는 소스를 `/utf-8`로 컴파일하라
- 서드파티 라이브러리는 `3rdparty/`에 버전을 고정해서 커밋하라. 패키지 관리자에 의존하지 마라
- 서드파티 헤더는 `SYSTEM`으로 추가해서 경고 정책이 서드파티 코드에 걸리지 않게 하라
- 시험 타깃(Catch2)은 별도 실행 파일로 만들고 배포 산출물에 포함하지 마라
- 시험 실행 파일은 `add_test`로 등록하고 `ctest --timeout`으로 실행하라. 제한 시간을 넘긴 시험은 교착으로 판정한다 (`testing` 스킬)
- `compile_commands.json`을 생성하라
- `ctest`는 빌드 디렉터리 안에서 실행하라. `--test-dir`은 CMake 3.20부터 있어 최소 버전 3.16에서 동작하지 않는다
- MSVC와 Ninja를 함께 쓰면 아래 기준 형태처럼 `VSLANG`을 고정하라. Ninja는 `/showIncludes` 출력에서 헤더 의존성을 얻는데, 구성할 때와 컴파일할 때의 출력 언어가 다르면 의존성이 기록되지 않고 오래된 오브젝트가 링크된다
- 다음 형태를 기준으로 삼아라

```cmake
cmake_minimum_required(VERSION 3.16)

# ninja reads header dependencies from the /showIncludes text. keep it in one language
if(CMAKE_HOST_WIN32)
  set(ENV{VSLANG} 1033)
endif()
project(st1 VERSION 1.0.0 LANGUAGES C CXX)
if(MSVC AND CMAKE_GENERATOR MATCHES "Ninja")
  foreach(language C CXX)
    if(NOT CMAKE_${language}_COMPILER_LAUNCHER)
      set(CMAKE_${language}_COMPILER_LAUNCHER ${CMAKE_COMMAND} -E env VSLANG=1033)
    endif()
  endforeach()
endif()

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

set(PROJECT_WARNINGS
  $<$<CXX_COMPILER_ID:MSVC>:/W4 /WX /utf-8>
  $<$<CXX_COMPILER_ID:GNU,Clang,AppleClang>:-Wall -Wextra -Wpedantic -Werror>
)

add_library(st1_core STATIC
  src/core/UvLoop.cpp
  src/core/MessageBus.cpp
  src/component/VmsComponent.cpp
  src/app/Application.cpp
)
target_include_directories(st1_core PUBLIC src)
target_include_directories(st1_core SYSTEM PUBLIC 3rdparty/libuv/include)
target_link_libraries(st1_core PUBLIC uv_a)
target_compile_options(st1_core PRIVATE ${PROJECT_WARNINGS})

add_executable(st1 src/app/main.cpp)
target_link_libraries(st1 PRIVATE st1_core)
target_compile_options(st1 PRIVATE ${PROJECT_WARNINGS})

add_executable(st1_tests
  tests/FrameReaderTest.cpp
  tests/BoundedQueueTest.cpp
)
target_link_libraries(st1_tests PRIVATE st1_core Catch2::Catch2WithMain)
target_compile_options(st1_tests PRIVATE ${PROJECT_WARNINGS})

enable_testing()
add_test(NAME st1_tests COMMAND st1_tests)
```

### 새니타이저
- 메모리 오류(SIGSEGV, use-after-free, 이중 해제)와 데이터 경쟁, 교착을 잡기 위해 새니타이저 구성을 둬라
- `PROJECT_SANITIZER` 캐시 변수로 고르고, 모든 타깃에 타깃 기반 명령으로 붙여라
  - `address`: AddressSanitizer + UndefinedBehaviorSanitizer
  - `thread`: ThreadSanitizer. `address`와 함께 쓸 수 없으므로 빌드 디렉터리를 따로 둬라
- GCC와 Clang에서 사용하라. MSVC는 `/fsanitize=address`만 지원한다
- 배포 산출물은 새니타이저 없이 `Release`로 빌드하라
- 새니타이저 경고는 억제하지 말고 고쳐라. 서드파티 코드에서 나는 경고만 억제 파일에 이유와 함께 등록하라

```cmake
set(PROJECT_SANITIZER "" CACHE STRING "empty, address or thread")

set(PROJECT_SANITIZER_FLAGS)
if(PROJECT_SANITIZER STREQUAL "address")
  set(PROJECT_SANITIZER_FLAGS -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer)
elseif(PROJECT_SANITIZER STREQUAL "thread")
  set(PROJECT_SANITIZER_FLAGS -fsanitize=thread -fno-omit-frame-pointer)
elseif(NOT PROJECT_SANITIZER STREQUAL "")
  message(FATAL_ERROR "unknown PROJECT_SANITIZER=${PROJECT_SANITIZER}")
endif()

target_compile_options(st1_core PRIVATE ${PROJECT_SANITIZER_FLAGS})
foreach(target st1 st1_tests)
  target_compile_options(${target} PRIVATE ${PROJECT_SANITIZER_FLAGS})
  target_link_options(${target} PRIVATE ${PROJECT_SANITIZER_FLAGS})
endforeach()
```

```bash
cmake -S . -B build-asan -G Ninja -DCMAKE_BUILD_TYPE=Debug -DPROJECT_SANITIZER=address
cmake --build build-asan
(cd build-asan && ASAN_OPTIONS=detect_leaks=1:abort_on_error=1 ctest --output-on-failure --timeout 300)

cmake -S . -B build-tsan -G Ninja -DCMAKE_BUILD_TYPE=Debug -DPROJECT_SANITIZER=thread
cmake --build build-tsan
(cd build-tsan && TSAN_OPTIONS=halt_on_error=1 ctest --output-on-failure --timeout 300)
```

### 퍼징
- 외부 바이트를 받는 함수(코덱, 프레임 조립, 파서)는 libFuzzer 대상으로 빌드하라 (`testing` 스킬의 퍼징)
- `PROJECT_FUZZ` 옵션으로 켜고, Clang으로만 빌드하라. 퍼징 빌드는 자체 새니타이저를 쓰므로 `PROJECT_SANITIZER`와 함께 켜지 마라
- 퍼즈 대상의 이름은 `fuzz_{snake_case}`, 소스는 `tests/fuzz/{ClassName}Fuzz.cpp`로 둬라
- 퍼즈 대상은 배포 산출물에 포함하지 마라

```cmake
option(PROJECT_FUZZ "build libFuzzer targets, clang only" OFF)

if(PROJECT_FUZZ)
  if(NOT CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    message(FATAL_ERROR "PROJECT_FUZZ requires clang")
  endif()
  if(NOT PROJECT_SANITIZER STREQUAL "")
    message(FATAL_ERROR "PROJECT_FUZZ sets its own sanitizers. leave PROJECT_SANITIZER empty")
  endif()
  set(PROJECT_FUZZ_FLAGS -fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer)
  target_compile_options(st1_core PRIVATE -fsanitize=fuzzer-no-link ${PROJECT_FUZZ_FLAGS})
  foreach(target st1 st1_tests)
    target_link_options(${target} PRIVATE ${PROJECT_FUZZ_FLAGS})
  endforeach()

  function(add_fuzz_target name source)
    add_executable(${name} ${source})
    target_link_libraries(${name} PRIVATE st1_core)
    target_compile_options(${name} PRIVATE -fsanitize=fuzzer ${PROJECT_FUZZ_FLAGS})
    target_link_options(${name} PRIVATE -fsanitize=fuzzer ${PROJECT_FUZZ_FLAGS})
  endfunction()

  add_fuzz_target(fuzz_perception_codec tests/fuzz/PerceptionCodecFuzz.cpp)
endif()
```

```bash
cmake -S . -B build-fuzz -G Ninja -DCMAKE_BUILD_TYPE=Debug \
  -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ -DPROJECT_FUZZ=ON
cmake --build build-fuzz
./build-fuzz/fuzz_perception_codec -max_total_time=60 -artifact_prefix=build-fuzz/ tests/fuzz/corpus/fuzz_perception_codec
```

### 버전과 빌드 정보
- 제품 버전은 `project(VERSION)` 한 곳에만 둬라. 소스, 설정 파일, 문서에 버전을 따로 적지 마라
- 버전, 커밋, 빌드 구성은 `configure_file`로 생성한 `app/BuildInfo.h`에서 읽어라
- 커밋은 `git describe --dirty`로 얻어라. 커밋하지 않은 변경이 있는 빌드는 `-dirty`가 붙는다
- 커밋 값은 구성 시점에 정해진다. 릴리스 빌드는 새로 구성한 빌드 디렉터리에서 만들고, `-dirty` 빌드를 배포하지 마라
- 다중 구성 생성기(Visual Studio)에서는 `CMAKE_BUILD_TYPE`이 비어 있으므로 Ninja로 빌드하라

`src/app/BuildInfo.h.in`

```cpp
#pragma once

constexpr const char* BUILD_VERSION = "@PROJECT_VERSION@";
constexpr const char* BUILD_COMMIT = "@PROJECT_COMMIT@";
constexpr const char* BUILD_TYPE = "@CMAKE_BUILD_TYPE@";
```

```cmake
execute_process(
  COMMAND git describe --always --dirty --abbrev=12
  WORKING_DIRECTORY ${CMAKE_SOURCE_DIR}
  OUTPUT_VARIABLE PROJECT_COMMIT
  OUTPUT_STRIP_TRAILING_WHITESPACE
  ERROR_QUIET
)
if(NOT PROJECT_COMMIT)
  set(PROJECT_COMMIT unknown)
endif()
configure_file(src/app/BuildInfo.h.in ${CMAKE_BINARY_DIR}/generated/app/BuildInfo.h @ONLY)
target_include_directories(st1_core PUBLIC ${CMAKE_BINARY_DIR}/generated)
```
