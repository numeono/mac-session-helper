import Foundation

func policy(_ leases: Int = 0, owns: Bool = false, busy: Bool = false,
            setup: Bool = false, eligible: Bool = true) -> UpdatePolicy {
    UpdatePolicy(activeTasks: leases, ownsUnlock: owns, unlocking: busy,
                 configuring: setup, eligible: eligible)
}
let idle = policy()
for state in [policy(1), policy(2, owns: true), policy(owns: true),
              policy(busy: true), policy(setup: true), policy(eligible: false)] {
    let gate = RestartGate()
    var resumed = 0
    precondition(!state.canRestart)
    precondition(gate.postpone(ifUnsafe: state) {
        precondition(gate.restarting && !gate.waiting)
        resumed += 1
    })
    precondition(gate.waiting && !gate.restarting)
    precondition(!gate.permits("begin") && gate.permits("renew") && gate.permits("end"))
    gate.retry(state)
    gate.retry(policy(owns: true))
    precondition(resumed == 0)
    gate.retry(idle)
    gate.retry(idle)
    precondition(resumed == 1 && !gate.waiting && gate.restarting)
    precondition(!gate.permits("begin") && !gate.permits("renew") && gate.permits("lock"))
    precondition(gate.permits("end") && gate.permits("status") && gate.permits("pause"))
    gate.reset()
    precondition(!gate.restarting)
}
let cancelled = RestartGate()
precondition(cancelled.postpone(ifUnsafe: policy(1)) { preconditionFailure() })
cancelled.reset()
cancelled.retry(idle)
precondition(!cancelled.waiting && !cancelled.restarting)
let immediate = RestartGate()
precondition(immediate.permits("begin"))
precondition(!immediate.postpone(ifUnsafe: idle) { preconditionFailure() })
precondition(immediate.restarting)
print("PASS restart deferral for active leases, unlock, relock, setup and inactive session, with cancel and one-shot resume")
