---
name: media-pipeline
description: 영상과 대용량 스트림의 파이프라인 규칙을 적용한다. 카메라 수집, 여러 채널의 동기화, 디코딩과 인코딩(FFmpeg, GStreamer, x264, 하드웨어 코덱), RTSP, 프레임 풀과 복사 줄이기, 단계 사이의 큐와 백프레셔, 영상 분할 저장, 프레임률 측정을 다룰 때 반드시 사용한다.
---

# 미디어 파이프라인 규칙

`architecture` 스킬의 "고속 데이터 영역" 모델을 전제로 한다. 제어 영역은 단일 루프로 두고, 영상은 `src/pipeline`의 작업 스레드에서만 다룬다.

## 구성

- 단계(수집, 동기화, 인코딩, 저장)마다 스레드와 입력 큐를 하나씩 두고, 설계 문서에 표로 남겨라: 단계, 스레드 수, 큐 상한, 넘침 정책, 정지 정책
- 제어 영역과는 시작과 정지 명령, 상태 스냅숏, 오류 통지로만 연결하라. 프레임을 `MessageBus`에 싣지 마라
- 입력은 인터페이스로 추상화하고, 실제 카메라, 파일 재생, 합성 영상이 같은 인터페이스를 구현하게 하라
- 작업 스레드가 예외나 예기치 않은 반환으로 끝나면 파이프라인을 오류 상태로 바꾸고 정지 순서를 시작하라. 실행 중에 정상 반환한 것도 오류다
- 정지는 데이터가 흐르는 순서로 하라: 수집을 멈추고, 각 단계의 큐를 비우고, 인코더에 남은 패킷을 꺼내고, 파일을 닫는다

## 프레임 메모리

- 프레임은 크기가 정해진 풀에서 빌리고, 단계 사이에는 참조만 넘겨라
- 풀의 크기는 모든 하류 큐의 상한, 처리 중인 프레임 수, 인코더가 붙잡는 참조 프레임 수의 합보다 커야 한다. 설정을 읽을 때 이 관계를 검사하라. 풀이 먼저 바닥나면 큐마다 정한 넘침 정책이 동작하지 않는다
- 풀이 비면 기다리지 말고 버린 뒤 세어라. 수집 스레드가 막히면 카메라 쪽 버퍼에서 알 수 없는 유실이 생긴다
- 풀보다 오래 사는 프레임이 있을 수 있다. 반환하는 쪽은 풀이 아직 있는지 확인하라
- 큐나 슬롯에서 밀려난 프레임은 락을 푼 뒤에 파괴하라. 소멸자가 풀의 락을 잡으므로 락 두 개가 겹친다
- 행의 간격(stride)과 폭은 다르다. 복사와 변환에서는 받은 간격을 쓰고, 해상도와 간격은 외부 값으로 검사하라 (P3)

`src/pipeline/FramePool.h`

```cpp
#pragma once

#include <cstddef>
#include <cstdint>
#include <memory>
#include <mutex>
#include <utility>
#include <vector>

struct frame_buffer {
    std::vector<uint8_t> bytes;
    int64_t captureTimeUs = 0;
};

// fixed number of frame buffers. a frame may outlive the pool
class FramePool {
public:
    FramePool(size_t capacity, size_t frameBytes)
        : _state(std::make_shared<pool_state>()) {
        _state->free.reserve(capacity);
        for (size_t i = 0; i < capacity; ++i) {
            auto frame = std::make_unique<frame_buffer>();
            frame->bytes.resize(frameBytes);
            _state->free.push_back(std::move(frame));
        }
    }

    // thread-safe. returns nullptr when every buffer is in use, so the caller drops and counts
    std::shared_ptr<frame_buffer> acquire() {
        std::unique_ptr<frame_buffer> frame;
        {
            const std::lock_guard<std::mutex> lock(_state->mutex);
            if (_state->free.empty()) {
                return nullptr;
            }
            frame = std::move(_state->free.back());
            _state->free.pop_back();
        }
        const std::weak_ptr<pool_state> owner = _state;
        return std::shared_ptr<frame_buffer>(frame.release(), [owner](frame_buffer* returned) {
            std::unique_ptr<frame_buffer> buffer(returned);
            const std::shared_ptr<pool_state> state = owner.lock();
            if (state) {
                const std::lock_guard<std::mutex> lock(state->mutex);
                state->free.push_back(std::move(buffer));  // capacity is reserved, does not allocate
            }
        });
    }

private:
    struct pool_state {
        std::mutex mutex;
        std::vector<std::unique_ptr<frame_buffer>> free;
    };

    std::shared_ptr<pool_state> _state;
};
```

## 채널 동기화

- 채널 사이의 시각 차이를 판정하기 전에 그 시각이 노출, 장치, 수신, 래치 중 무엇인지 밝혀라 (`architecture` 스킬의 "시각의 의미"). 래치 시각의 차이는 화면 내용의 동기를 증명하지 않는다
- 새 프레임이 없어 이전 프레임을 다시 쓰면 반복 표시와 원래 시각을 함께 남기고, 동기화 성공으로 세지 마라
- 함께 정렬되어야 하는 채널은 인코딩하기 전의 한 지점에서 세트 전체를 버려라. 채널마다 따로 버리면 프레임 번호가 서로 어긋난다
- 판정 결과를 세트마다 기록하라: 틱 번호, 채널별 시각, 차이, 판정

## 인코딩과 패킷

- 인코딩한 패킷을 하나라도 잃으면 그 채널은 다음 IDR 프레임까지 버려라. 참조가 끊긴 프레임은 디코더에서 깨진 화면이 된다. 잃은 구간을 기록하라
- 분할 파일은 IDR 프레임에서 시작하고, SPS와 PPS처럼 디코딩에 필요한 헤더를 파일마다 넣어라
- 함께 보는 채널과 시각 기록은 같은 틱에서 나눠라
- 인코더의 지연과 참조 프레임 수, 키 프레임 간격, 비트레이트 방식을 설정에 적고 시작 로그에 남겨라
- 코덱 라이브러리의 오류는 모두 확인하고, 라이브러리의 로그는 자체 로거로 모아라. 디코더의 오류 하나로 연결을 끊지 말고 다음 키 프레임에서 회복하라. 오류가 이어지면 다시 연결하라
- 하드웨어 코덱을 쓰지 못할 때 소프트웨어로 넘어가면 로그와 화면에 밝혀라. 처리량이 달라진다

## 측정

- 수집, 동기화, 인코딩, 저장의 처리 수와 버림 수를 단계마다 세어라. 단계 사이의 차이로 병목을 찾을 수 있어야 한다
- 프레임률은 이벤트가 생긴 스레드의 시각으로 시간 창에서 세어 구하라 (`architecture` 스킬의 "주기와 비율")
- 풀의 최소 여유, 큐 고수위, 단계별 처리 시간의 최악값을 `STAT` 로그에 남겨라

저장은 `storage` 스킬을 따르라.

## 시험

- [ ] 카메라 한 대의 연결을 끊고, 같은 프레임을 반복하고, 해상도를 도중에 바꿨을 때 상태가 바뀐다
- [ ] 인코더와 저장을 느리게 만들었을 때 메모리가 늘지 않고, 세트 단위로 버리고, 회복한다
- [ ] 풀을 파괴한 뒤에 프레임을 놓아도 안전하다 (`address`, `thread` 빌드)
- [ ] 제품 코드와 독립된 도구로 채널마다 프레임 수, 시작 프레임의 종류, 기록된 세트 수를 비교한다. 채널 파일이 통째로 없으면 실패한다
- [ ] 최대 채널 수와 해상도로 한 시간 이상 돌려 처리량과 버림 수를 기록한다
