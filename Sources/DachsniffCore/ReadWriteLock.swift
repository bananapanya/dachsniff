import Foundation

/// `pthread_rwlock_t` 래퍼. 여러 검색이 동시에 읽고, 갱신은 혼자 쓴다.
///
/// macOS에서는 쓰기를 기다리는 쪽이 있으면 새 읽기도 기다린다(쓰기 우선). 그래서 읽기 하나가 잠금을 오래 들고 있으면
/// 쓰기 하나를 사이에 두고 모든 읽기가 멈춘다. 잠금 안에서는 오래 걸리는 일을 하지 않는다.
final class ReadWriteLock {
    private let lock: UnsafeMutablePointer<pthread_rwlock_t>

    init() {
        lock = .allocate(capacity: 1)
        lock.initialize(to: pthread_rwlock_t())
        pthread_rwlock_init(lock, nil)
    }

    deinit {
        pthread_rwlock_destroy(lock)
        lock.deinitialize(count: 1)
        lock.deallocate()
    }

    func read<T>(_ body: () throws -> T) rethrows -> T {
        pthread_rwlock_rdlock(lock)
        defer { pthread_rwlock_unlock(lock) }
        return try body()
    }

    /// 기다리지 않고 읽는다. 누가 쓰고 있거나 쓰려고 기다리면 nil.
    func tryRead<T>(_ body: () throws -> T) rethrows -> T? {
        guard pthread_rwlock_tryrdlock(lock) == 0 else { return nil }
        defer { pthread_rwlock_unlock(lock) }
        return try body()
    }

    func write<T>(_ body: () throws -> T) rethrows -> T {
        pthread_rwlock_wrlock(lock)
        defer { pthread_rwlock_unlock(lock) }
        return try body()
    }
}
