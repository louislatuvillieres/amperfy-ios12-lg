import Foundation

class ConcurrentTaskGroup {
    
    private var activeTasksSemaphore: DispatchSemaphore
    private var activeTasksTracker: DispatchGroup
    let maxTaskSlots: Int
    
    init(taskSlotsCount: Int) {
        maxTaskSlots = taskSlotsCount
        activeTasksSemaphore = DispatchSemaphore(value: maxTaskSlots)
        activeTasksTracker = DispatchGroup()
    }
    
    func waitForSlot() {
        activeTasksSemaphore.wait()
        activeTasksTracker.enter()
    }
    
    func taskFinished() {
        activeTasksTracker.leave()
        activeTasksSemaphore.signal()
    }
    
    func waitTillAllTasksFinished() {
        activeTasksTracker.wait()
    }
    
}
