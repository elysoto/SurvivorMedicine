-- Isolated feasibility experiment, NOT an enabled game mod.
-- These coefficients are from this installation's BodyPart.DamageUpdate.
-- Do not install this as a production bridge: the harness exercises its failures.
local Probe = {}

function Probe.continuousPartDose(part, multiplier)
    local rate = 0
    local covered = part:bandaged()
    if part:getDeepWoundTime() > 0 and not part:stitched() then
        rate = rate + (covered and 1.5625 or 3.125)
    end
    if part:getScratchTime() > 0 and not covered then rate = rate + 0.9375 end
    if part:getCutTime() > 0 and not covered then rate = rate + 1.875 end
    if part:getBiteTime() > 0 and not covered then rate = rate + 2.1875 end
    if part:haveBullet() then rate = rate + (covered and 1.5625 or 3.125) end
    if part:getBurnTime() > 0 and not covered then rate = rate + 3.75 end
    if part:getFractureTime() > 0 and not part:isSplint() then rate = rate + 3.125 end
    -- Bleeding is deliberately absent: ReduceGeneralHealth distributes that
    -- damage across ALL parts using location weights, and has its own callback.
    return rate * part:getDamageScaler() * multiplier
end

function Probe.creditAhead(part, multiplier)
    local before = part:getHealth()
    local predicted = Probe.continuousPartDose(part, multiplier)
    part:AddHealth(predicted)
    return { before = before, predicted = predicted,
        credited = part:getHealth() - before }
end

return Probe
