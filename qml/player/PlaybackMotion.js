// Artwork equations ported from player/artwork-motion.js.
// AeroUI press/icon response ported from vendor/aeroui (MIT).
function artworkStep(value, velocity, playing, dt) {
    const omega = 4*Math.PI, target = playing ? 1 : 0.73;
    const decay = omega*(playing ? 0.6 : 1), d = value-target;
    const envelope = Math.exp(-decay*dt);
    if (playing) {
        const f=omega*0.8, c=(velocity+decay*d)/f;
        value=target+envelope*(d*Math.cos(f*dt)+c*Math.sin(f*dt));
        velocity=envelope*((c*f-decay*d)*Math.cos(f*dt)-(d*f+decay*c)*Math.sin(f*dt));
    } else {
        const c=velocity+omega*d;
        value=target+envelope*(d+c*dt);
        velocity=envelope*(velocity-omega*c*dt);
    }
    const a=-omega*omega*(value-target)-2*decay*velocity;
    const resting=Math.abs(value-target)<0.01 && (playing
        ? Math.abs(velocity)<0.01 && Math.abs(a)<0.01 : velocity<0.01 && a<0.01);
    return { value: resting ? target : value, velocity: resting ? 0 : velocity, moving: !resting };
}
