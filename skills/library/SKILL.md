---
name: library
description: 다른 프로그램에 배포하는 라이브러리와 SDK의 규칙을 적용한다. DLL이나 공유 라이브러리, extern "C" 공개 API, 공개 헤더, 콜백 계약, ABI 호환과 SOVERSION, 심벌 내보내기, 런타임 요구 버전, SDK 패키지와 예제와 매뉴얼을 만들거나 바꿀 때 반드시 사용한다.
---

# 배포 라이브러리 규칙

라이브러리는 남의 프로세스 안에서 돈다. 호출하는 쪽의 컴파일러, 스레드, 시그널, 종료 순서를 정할 수 없다고 가정하라.

## 다른 스킬과의 관계

- `architecture` 스킬의 스레드 격리, 경계 검사, 큐, 연결 복구는 내부 구현에 그대로 적용한다
- `main`, `Application`, 시간별 로그 파일, 시작 로그, 시그널 처리 규칙은 적용하지 않는다
- 공개 C API에는 `cpp` 스킬의 `bool` 반환, `enum class`, `ByteView` 규칙 대신 이 문서를 적용한다

## 공개 C API

- 상태는 불투명 핸들에 담아라. 전역 연결 하나로 만들면 장치 두 대를 쓰는 프로그램이 프로세스를 나눠야 한다
- 실패할 수 있는 함수는 오류 코드를 반환하라. 오류 코드의 값은 고정하고, 지우거나 다시 쓰지 마라
- 모든 공개 함수에서 예외를 잡아 오류 코드로 바꿔라. C 경계를 넘는 예외는 호출한 프로그램을 끝낸다. 메모리 할당과 스레드 생성도 예외를 던진다
- 포인터와 길이를 함께 받고, 널과 길이를 검사하라. 실수는 `std::isfinite`로, 고정 길이 문자열은 끝 표시가 있는지 검사하라 (P3)
- 호출자가 할당하는 구조체의 첫 필드에 `struct_size`를 두어라. 뒤에 필드를 추가해도 옛 호출자를 구분할 수 있다
- 메모리는 할당한 쪽이 해제하라. 라이브러리가 할당한 것을 돌려주면 해제 함수도 함께 제공하라
- 호출 규약과 내보내기 표시를 매크로 하나로 모든 공개 함수에 붙여라
- 블로킹하는 함수는 최대 시간을 헤더에 적어라
- 필드마다 단위, 범위, 부호의 방향, 유효하지 않음을 뜻하는 값을 헤더에 적어라. 호출자가 준 값을 조용히 바꾸지 마라

`include/device_sdk.h`

```c
#ifndef DEVICE_SDK_H
#define DEVICE_SDK_H

#include <stdint.h>

#if defined(_WIN32)
#define DEVICE_CALL __cdecl
#if defined(DEVICE_SDK_BUILD)
#define DEVICE_API __declspec(dllexport)
#else
#define DEVICE_API __declspec(dllimport)
#endif
#else
#define DEVICE_CALL
#define DEVICE_API __attribute__((visibility("default")))
#endif

#ifdef __cplusplus
extern "C" {
#endif

typedef struct device_handle device_handle_t;

/* values are fixed. add new codes at the end */
typedef enum device_result {
    DEVICE_OK = 0,
    DEVICE_ERR_ARGUMENT = -1,
    DEVICE_ERR_MEMORY = -2,
    DEVICE_ERR_CALLBACK_THREAD = -3,
    DEVICE_ERR_INTERNAL = -4
} device_result_t;

typedef struct device_frame {
    uint32_t struct_size;  /* bytes, set by the library */
    uint32_t sequence;     /* increases by one per frame, wraps to 0 */
    int64_t receive_us;    /* host monotonic clock when the last byte arrived */
} device_frame_t;

/* runs on the dispatch thread of the library. frame is valid only during the call.
 * device_close() from inside the callback returns DEVICE_ERR_CALLBACK_THREAD */
typedef void(DEVICE_CALL *device_frame_callback_t)(const device_frame_t *frame, void *userdata);

DEVICE_API int32_t DEVICE_CALL device_open(device_handle_t **handle);

/* replaces callback and userdata together. NULL removes the callback */
DEVICE_API int32_t DEVICE_CALL device_set_frame_callback(device_handle_t *handle, device_frame_callback_t callback,
                                                         void *userdata);

/* blocks until the dispatch thread ends. no callback runs after it returns. NULL is ignored */
DEVICE_API int32_t DEVICE_CALL device_close(device_handle_t *handle);

#ifdef __cplusplus
}
#endif

#endif
```

공개 함수는 아래처럼 한 함수를 거쳐 예외를 막는다.

`src/sdk/DeviceSdk.cpp`

```cpp
#include "device_sdk.h"

#include <exception>
#include <memory>
#include <new>

#include "sdk/DeviceSession.h"
#include "util/log/Logger.h"

struct device_handle {
    DeviceSession session;
};

namespace {

// no exception may cross the C boundary
template <typename Function>
int32_t guarded(Function&& function) noexcept {
    try {
        return function();
    } catch (const std::bad_alloc&) {
        return DEVICE_ERR_MEMORY;
    } catch (const std::exception& error) {
        LOG_ERROR(app, sys, "api call failed message={}", error.what());
        return DEVICE_ERR_INTERNAL;
    } catch (...) {
        return DEVICE_ERR_INTERNAL;
    }
}

}  // namespace

int32_t DEVICE_CALL device_open(device_handle_t** handle) {
    if (handle == nullptr) {
        return DEVICE_ERR_ARGUMENT;
    }
    *handle = nullptr;
    return guarded([handle]() -> int32_t {
        auto created = std::make_unique<device_handle>();
        *handle = created.release();
        return DEVICE_OK;
    });
}

int32_t DEVICE_CALL device_set_frame_callback(device_handle_t* handle, device_frame_callback_t callback,
                                              void* userdata) {
    if (handle == nullptr) {
        return DEVICE_ERR_ARGUMENT;
    }
    return guarded([handle, callback, userdata]() -> int32_t {
        handle->session.set_frame_callback(callback, userdata);
        return DEVICE_OK;
    });
}

int32_t DEVICE_CALL device_close(device_handle_t* handle) {
    if (handle == nullptr) {
        return DEVICE_OK;
    }
    return guarded([handle]() -> int32_t {
        // joining the dispatch thread from its own callback would never return
        if (handle->session.isDispatchThread()) {
            return DEVICE_ERR_CALLBACK_THREAD;
        }
        const std::unique_ptr<device_handle> owned(handle);
        owned->session.stop();
        return DEVICE_OK;
    });
}
```

## 콜백

- 콜백마다 다음을 헤더에 적어라: 호출하는 스레드, 포인터가 유효한 기간, 콜백 안에서 불러도 되는 함수, 해제 뒤 호출 여부, 콜백이 늦을 때 버리는 정책
- 모든 콜백에 `void* userdata`를 두고, 함수 포인터와 함께 한 번에 바꿔라. 따로 바꾸면 새 함수가 옛 데이터를 받는다
- 네트워크 스레드에서 사용자 콜백을 직접 부르지 마라. 상한 있는 큐를 거쳐 전달 스레드에서 불러라
- 락을 쥔 채 콜백을 부르거나 전달 스레드를 `join()`하지 마라. 콜백이 공개 함수를 부르면 교착된다
- 콜백 안에서 금지한 호출은 문서로만 막지 말고 스레드를 확인해 오류 코드로 거절하라. `detach()`로 피하지 마라
- 해제 함수가 돌아온 뒤에는 콜백을 부르지 마라

## 호스트 프로세스

- 시그널 처리기, 작업 디렉터리, 로캘, 표준 출력을 바꾸거나 쓰지 마라. 끊긴 소켓의 `SIGPIPE`는 `MSG_NOSIGNAL`이나 라이브러리 스레드의 시그널 마스크로 막아라
- 로그는 기본으로 끄고, 수준과 받을 콜백을 정하는 함수를 제공하라. 해제한 뒤의 로그 호출도 안전해야 한다
- 전역 객체의 소멸자에서 스레드를 정리하지 마라. 명시적인 해제 함수를 두고, 부르지 않고 종료했을 때의 동작을 적어라
- 내부에서 쓰는 서드파티의 타입과 헤더를 공개 헤더에 드러내지 마라

## 호환과 버전

| 바뀐 것 | 깨지는 것 | 올릴 버전 |
| --- | --- | --- |
| 구조체 크기나 오프셋, 함수 시그니처, 열거 값, 함수 삭제 | 바이너리(ABI) | `MAJOR`, `SOVERSION` |
| 필드나 함수의 이름만 바뀜 | 소스 | `MAJOR` |
| 블로킹 여부, 콜백 스레드, 단위, 기본값 | 동작 | `MAJOR` |
| 함수 추가, 구조체 끝에 필드 추가(`struct_size`로 구분) | 없음 | `MINOR` |

- 공개 구조체 전부의 크기와 필드 오프셋을 `static_assert`로 고정하라. 지원하는 비트 수(x86, x64)마다 확인하라
- 배열의 원소로 넘기는 구조체에는 필드를 추가하지 마라. 원소 크기가 달라져 옛 호출자가 어긋난다
- 내보낸 심벌을 공개 API 목록과 정확히 비교하라. 기본 가시성을 숨김으로 하고, Linux에서는 링커 버전 스크립트로 C++ 표준 라이브러리 심벌까지 막아라
- 버전을 돌려주는 함수를 제공하고, 헤더의 버전 매크로와 비교할 수 있게 하라. 바이너리에 커밋도 넣어라 (`cmake` 스킬)

## 빌드와 패키지

- 배포하는 헤더와 바이너리는 한 커밋의 한 번의 빌드에서 함께 만들어라. 모든 플랫폼의 패키지에 같은 헤더가 들어 있는지 검사하라. 헤더만 새것이면 필드 위치가 어긋난 채 실행된다
- 지원할 가장 오래된 glibc, libstdc++, MSVC 런타임을 정하고, 동봉한 서드파티까지 요구 심벌 버전을 검사하라
- 바이너리에 빌드 장비의 경로, 내부 이름, 절대 `RUNPATH`가 남았으면 실패시켜라
- 패키지와 저장소에 `.so` 심볼릭 링크를 넣지 말고 SONAME 이름의 실제 파일을 넣어라. Windows에서 체크아웃하면 링크가 텍스트 파일로 바뀐다
- `.gitattributes`에 바이너리 확장자(`*.dll binary`, `*.docx binary` 등)를 적어라. 줄 끝 변환이 파일을 손상시킨다
- 매뉴얼과 README의 버전, 함수 목록, 구조체는 헤더에서 생성하거나 헤더와 대조하라
- 서드파티의 라이선스 원문과 고지 파일을 넣고, 고지한 버전을 실제 헤더와 대조하라

## 시험

- [ ] 공개 헤더 하나만 include한 `.c` 파일이 지원하는 모든 컴파일러의 기본 옵션과 가장 엄격한 경고에서 컴파일된다. 공개 헤더의 주석은 ASCII로 써서 코드 페이지의 영향을 받지 않게 한다
- [ ] 압축을 푼 최종 패키지만으로 예제를 빌드하고, 가짜 장치에 붙여 데이터를 받는다. 모든 플랫폼에서 한다
- [ ] 이전 릴리스로 빌드한 예제가 새 바이너리에서 그대로 실행된다 (`MAJOR`가 같을 때)
- [ ] 콜백 안에서 해제, 다른 스레드에서 동시에 해제, 해제하지 않고 종료를 시험한다
- [ ] 공개 C 함수를 직접 부르는 시험이 있다. 내부 클래스의 시험만으로는 경계의 검사와 예외 처리를 확인할 수 없다
