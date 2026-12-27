// Continuous corners: the curve starts early and tightens slowly instead of jumping from a
// straight line into a circle. The same field as the Liquid Glass surfaces. It reaches about
// 1.53 radii along each side, and turns into a plain circle where there is no room for that,
// so pills stay pills.

// Signed distance to one corner. `inside` is how far the point is from its two sides,
// `room` how far the curve may reach along them.
float cornerDistance(vec2 inside, vec2 room, float radius) {
    const float K = 1.5286649465560913;
    vec2 d = -inside;
    float rho = clamp(radius, 0.0, min(room.x, room.y));
    if (rho <= 0.0001)
        return length(max(d, vec2(0.0))) + min(max(d.x, d.y), 0.0);

    vec2 circular = clamp((vec2(K) - room / rho) / 0.5286650061607361, 0.0, 1.0);
    float r0 = rho * K;
    vec2 cq = d + mix(r0, rho, max(circular.x, circular.y));

    vec2 uv = max(vec2(0.0), (d + r0) / r0);
    float reach = length(uv);
    float longest = max(uv.x, uv.y);
    float t = longest == 0.0 ? 0.0 : clamp(min(uv.x, uv.y) / longest, 0.0, 1.0);
    float poly = 3.1560099124908447 - 0.9260540008544922 * t;
    poly = poly * t - 3.6412200927734375;
    poly = poly * t + 1.268030047416687;
    poly = poly * t + 0.2685309946537018;
    float smoothed = reach + 1.0 - 1.0 / (1.0 - t * t * clamp(reach, 0.0, 1.0) * poly);
    float circle = 0.6541655659675598 * length(max(vec2(0.0), K * uv - 0.5286650061607361)) + 0.3458344340324402;

    float side = uv.y > uv.x ? 1.0 : -1.0;
    float dn = mix(mix(smoothed, circle, circular.x), mix(smoothed, circle, circular.y),
                   clamp(0.5 - side + side * t, 0.0, 1.0)) - 1.0;
    return min(max(cq.x, cq.y), 0.0) + r0 * dn;
}

// A rectangle from 0,0 to `size` with its own radius at the top and at the bottom.
float roundedDistance(vec2 p, vec2 size, float top, float bottom) {
    float across = min(p.x, size.x - p.x);
    float half_ = size.y * 0.5;
    // Next to a square corner the curve may use the whole side.
    vec2 topRoom = vec2(size.x * 0.5, bottom > 0.0 ? half_ : size.y);
    vec2 bottomRoom = vec2(size.x * 0.5, top > 0.0 ? half_ : size.y);
    return max(cornerDistance(vec2(across, p.y), topRoom, top),
               cornerDistance(vec2(across, size.y - p.y), bottomRoom, bottom));
}

float roundedDistance(vec2 p, vec2 size, float radius) {
    return cornerDistance(min(p, size - p), size * 0.5, radius);
}
