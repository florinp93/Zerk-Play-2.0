//!PARAM PHASES
//!TYPE int
//!MINIMUM 1
//!MAXIMUM 10
4

//!PARAM GAIN
//!TYPE float
//!MINIMUM 0.1
//!MAXIMUM 1.0
0.7

//!PARAM REVERSE
//!TYPE int
//!MINIMUM 0
//!MAXIMUM 1
0

//!HOOK OUTPUT
//!BIND HOOKED
//!DESC zerk beam simulator

vec3 beam_overlap(vec3 energy, float start, float n) {
    vec3 first = clamp(min(vec3(start + 1.0), energy) - vec3(start), 0.0, 1.0);
    vec3 second = clamp(min(vec3(start + 1.0), vec3(n) + energy) - vec3(max(start, n)), 0.0, 1.0);
    return first + second;
}

vec4 hook() {
    vec4 color = HOOKED_texOff(0);
    if (PHASES < 2)
        return color;
    float n = float(PHASES);
    float row = REVERSE == 1 ? 1.0 - HOOKED_pos.y : HOOKED_pos.y;
    float phase = float(frame % PHASES);
    float start = mod(phase - row * n, n);
    vec3 linear = pow(clamp(color.rgb, 0.0, 1.0), vec3(2.2));
    vec3 energy = linear * n * GAIN;
    color.rgb = pow(beam_overlap(energy, start, n), vec3(1.0 / 2.2));
    return color;
}
