-- Objetos aislados del catálogo. q está en radios aparentes y pixel en las
-- mismas unidades; la cámara y la máscara de bioma las aplica el pase común.
return [[
vec4 clusterStars(vec2 uv, vec2 dx, vec2 dy) {
    // Integrar la huella de píxel evita que una gigante puntual parpadee en
    // los pasos entre texeles o adquiera otro brillo en una pantalla de alta DPI.
    return 0.25*(Texel(cloudField,uv+dx+dy,-1.0)+Texel(cloudField,uv+dx-dy,-1.0)
                +Texel(cloudField,uv-dx+dy,-1.0)+Texel(cloudField,uv-dx-dy,-1.0));
}

vec3 globularCluster(vec2 q, float seed, vec4 form, float pixel) {
    float flattening = 0.86+0.14*form.z*form.z;
    q.y /= flattening;
    float r = length(q);
    if (r>=1.85) return vec3(0.0);
    float coreRadius = 0.12+0.13*form.y;
    float profile = 1.0/(1.0+dot(q,q)/(coreRadius*coreRadius));
    float edge = 1.0-smoothstep(1.05,1.85,r);
    vec2 phase = fract(seed*vec2(0.311,0.137));
    // El campo alfa guarda estrellas filtradas con mipmaps. Capas de distinta
    // escala resuelven las gigantes del halo y el enjambre de estrellas débiles.
    vec2 dx = vec2(0.25*pixel,0.0);
    vec2 dy = vec2(0.0,0.25*pixel/flattening);
    float giantScale = 0.27+0.08*form.x;
    vec4 giants = clusterStars(q*giantScale+phase,dx*giantScale,dy*giantScale);
    float members = clusterStars(turn(q)*0.61+phase.yx,turn(dx)*0.61,turn(dy)*0.61).a;
    float faint = clusterStars(q*1.37-phase,dx*1.37,dy*1.37).a;
    vec3 tint = mix(vec3(0.95,0.68,0.43),vec3(0.72,0.80,1.0),smoothstep(0.28,0.67,giants.g));
    vec3 light = vec3(0.91,0.80,0.65)*profile*(0.34+0.11*form.w);
    light += vec3(0.90,0.86,0.77)*(1.36*faint+1.55*members)*sqrt(profile);
    light += tint*giants.a*2.62/(1.0+2.42*r*r);
    return edge*(light/(vec3(1.0)+0.33*light));
}

vec3 stellarShells(vec2 q, float seed, vec4 form, float pixel) {
    if (dot(q,q)>5.76) return vec3(0.0);
    vec2 plane = vec2(q.x,q.y/(0.70+0.26*form.x));
    vec3 textureField = Texel(cloudField,0.25*plane+fract(seed*0.31)).rgb-0.5;
    vec3 oldStars = mix(vec3(0.88,0.65,0.45),vec3(0.77,0.77,0.73),form.w);
    float shells = 0.0;
    for (int i=0;i<3;i++) {
        if (i==2 && form.z<0.0) break;
        float n = float(i);
        float angle = 1.7*form.z+n*(2.62+0.41*form.w);
        vec2 axis = vec2(cos(angle),sin(angle));
        vec2 d = plane-axis*(0.04+0.09*n);
        float r = length(d);
        vec2 facing = d/max(r,0.001);
        float tangent = dot(facing,vec2(-axis.y,axis.x));
        float lip = (0.53+0.55*n)*(0.88+0.24*form.y)+0.058*textureField.r
                  + (0.09+0.05*n)*tangent*(0.30+form.y+tangent)-r;
        float width = lip>0.0 ? 0.14+0.04*n : 0.028+0.007*n;
        float filtered = sqrt(width*width+pixel*pixel);
        float arc = smoothstep(0.22,0.94,dot(facing,axis)+0.45*textureField.g);
        shells += arc*exp(-lip*lip/(filtered*filtered))*width/filtered/(1.0+0.36*n);
    }
    return oldStars*shells*(0.18+0.16*textureField.b);
}

vec3 opticalJet(vec2 q, vec4 shape, float seed, vec4 form, float pixel) {
    float tilt = 0.31*sin(seed)+1.5708+0.20*form.z;
    if (fract(seed*0.37)>0.5) tilt += 3.14159;
    vec2 axis = vec2(cos(tilt),sin(tilt));
    float along = dot(q,axis);
    float extent = (1.24+0.82*form.y)*(shape.x==3.0 ? 1.0 : sqrt(max(0.20,1.0-shape.y*shape.y)));
    float gain = 1.0;
    if (along<0.0) {
        extent *= 0.42;
        gain = 0.045+0.12*form.w;
    }
    float t = abs(along)/extent;
    if (t>=1.0) return vec3(0.0);
    float y = dot(q,vec2(-axis.y,axis.x))-sign(along)*form.z*(0.21*t*t+0.023*sin(8.0*t)*t);
    float width = 0.017+0.067*t;
    if (abs(y)>4.0*width+2.0*pixel) return vec3(0.0);
    float filtered = sqrt(width*width+pixel*pixel);
    float spine = exp(-y*y/(filtered*filtered))*width/filtered;
    float sheath = exp(-0.19*y*y/(filtered*filtered))*0.19;
    float phase = t*(18.0+10.0*form.x)+2.2*sin(8.5*t+seed);
    float knot = pow(0.5+0.5*cos(phase),4.0);
    vec3 gas = Texel(cloudField,q*0.43+fract(seed*0.33)).rgb;
    knot *= smoothstep(0.18,0.70,gas.r);
    vec3 blue = mix(vec3(0.51,0.69,0.93),vec3(0.81,0.87,1.0),knot);
    return gain*blue*(spine*(0.24+0.75*knot)+sheath*gas.g)*(1.0-smoothstep(0.66,1.0,t));
}

vec3 lensedSource(vec2 q, float seed, vec4 form, float pixel) {
    // Lente isotérmica con cizalla. Cada píxel consulta la misma galaxia de
    // fondo en el plano fuente: sus nudos reaparecen en los arcos opuestos.
    float ring = 0.64+0.33*form.x;
    float r = length(q);
    if (r<0.24*ring || r>1.83*ring) return vec3(0.0);
    vec2 beta = q-(ring/r)*q-(0.035+0.055*form.w)*vec2(q.x,-q.y);
    vec2 axis = vec2(cos(seed),sin(seed));
    beta -= axis*ring*(0.12+0.18*form.y);
    vec2 source = vec2(dot(beta,axis),dot(beta,vec2(-axis.y,axis.x)));
    vec2 widths = ring*vec2(0.052+0.020*form.w,0.086+0.045*form.x);
    vec2 filtered = sqrt(widths*widths+vec2(pixel*pixel));
    vec2 d = source/filtered;
    float flux = exp(-0.65*dot(d,d));
    vec2 knot = (source-widths*vec2(0.24,0.63))/filtered;
    flux += 0.58*exp(-3.8*dot(knot,knot));
    return vec3(0.43,0.72,0.91)*flux*(widths.x/filtered.x)*(0.58+0.14*form.y);
}
]]
