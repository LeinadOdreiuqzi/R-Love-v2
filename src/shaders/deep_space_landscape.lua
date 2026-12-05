-- Un cuadrilátero abarca una celda de la retícula de biomas. Sólo las cuatro
-- esquinas pueden influir en ella. El ruido usa fases pequeñas a cualquier distancia.
return [[
extern vec4 footprints[4]; // dirección del eje, radio, anchura relativa
extern vec4 scene[2];      // tipo de paisaje, fase, compañera y escala angular inversa
extern vec4 sceneFrame[2]; // dirección y desplazamiento en cada plano
extern vec2 dustDrift[2];  // movimiento relativo del polvo en los ejes de la franja
extern vec4 profiles[4];   // hasta dos galaxias por plano
extern vec4 morphologies[4]; // tipo, relación de ejes proyectada, enrollamiento, brazos
extern vec4 encounters[2]; // eje hacia la compañera, separación en radios, curvatura con signo
extern vec2 passages; // 0 aislada, 1 primer paso, 2 después del paso, 3 fusión avanzada
extern vec4 galaxyLayouts[2]; // radios y vector del núcleo principal al secundario
extern Image cloudField;
extern vec3 view;          // origen de cámara en píxeles físicos, escala inversa
extern float coreRadius;
extern vec2 visibility;

vec2 chunkDelta(vec2 uv) {
    return vec2(2.0*uv.x-uv.y, uv.x+2.0*uv.y);
}

vec2 turn(vec2 p) {
    return vec2(0.8*p.x-0.6*p.y, 0.6*p.x+0.8*p.y);
}

vec3 diskColor(float young) {
    return mix(vec3(0.82,0.60,0.40), vec3(0.46,0.66,0.94), young);
}

// El polvo absorbe más azul. La cantidad de luz detrás de él limita su contraste.
vec3 transmitted(float dust) {
    return exp(-dust*vec3(0.72,1.02,1.42));
}

vec3 galacticBand(vec2 p, vec2 drift, float seed, vec4 form, out float column) {
    column = 0.0;
    vec2 phase = fract(seed*vec2(0.173,0.367));
    float halfWidth = mix(40.0,112.0,form.x);
    float bend = sin(p.x/370.0 + seed)*form.z*halfWidth;
    vec2 q = vec2(p.x, (p.y-bend)/halfWidth);
    float lengthScale = mix(700.0,1200.0,form.y);
    if (abs(q.y)>7.0 || abs(q.x)>3.6*lengthScale) return vec3(0.0);
    vec2 n = vec2(q.x/1100.0,q.y*0.080) + phase;
    vec3 broad = Texel(cloudField,n).rgb - 0.5;
    vec3 clouds = Texel(cloudField,turn(n*2.71) + 0.12*broad.rg).rgb - 0.5;
    vec2 folds = turn(n*6.3) + 0.12*broad.gb + 0.052*clouds.rg;
    vec3 wisps = Texel(cloudField,folds).rgb - 0.5;
    float fine = Texel(cloudField,turn(folds*2.6)+0.048*wisps.gb).r - 0.5;
    float cloudLight = max(0.08, 0.72 + 1.25*broad.g + 0.84*clouds.b + 0.46*wisps.r + 0.22*fine);
    float radial = q.x/lengthScale;
    float along = exp(-radial*radial);
    float ridge = q.y - 0.95*broad.r - 0.45*clouds.g;
    float disk = exp(-0.82*ridge*ridge);
    // El brazo joven es más estrecho que la población vieja del centro.
    float longitude = (q.x-295.0*sin(seed))/mix(235.0,460.0,form.y);
    float nucleus = exp(-longitude*longitude-0.72*ridge*ridge);
    float armY = ridge - 0.50*broad.b + 0.24*sin(q.x/230.0+seed);
    float youngArm = exp(-2.8*armY*armY)*smoothstep(-0.17,0.24,broad.g+0.55*clouds.b);
    vec3 light = diskColor(0.72*form.w)*disk*(0.07+0.34*cloudLight*cloudLight);
    light += vec3(0.92,0.73,0.52)*nucleus*(0.08+0.27*form.y);
    light += vec3(0.54,0.67,0.88)*youngArm*form.w*0.17;
    // Concentraciones estelares detrás de los bancos de polvo.
    vec2 starUV = p/185.0 + phase + 0.18*broad.rg;
    float stellar = Texel(cloudField,starUV).a + 0.60*Texel(cloudField,turn(starUV)*1.48).a;
    vec3 starColor = mix(vec3(0.83,0.71,0.57),vec3(0.70,0.81,0.97),form.w);
    light += starColor*(0.070+0.81*stellar)*disk*cloudLight;
    light += vec3(0.87,0.75,0.58)*stellar*nucleus*(0.12+0.23*form.y);
    vec2 frontUV = n + vec2(drift.x/1100.0,0.080*drift.y/halfWidth);
    vec3 front = Texel(cloudField,turn(frontUV*4.6)+0.13*broad.br+0.06*clouds.gb).rgb-0.5;
    float dustY = ridge + drift.y/halfWidth + 0.20 + 1.45*broad.b + 0.75*clouds.r + 0.46*front.g + 0.10*fine;
    float opening = 0.62*exp(-longitude*longitude)*form.y;
    float second = dustY - (0.21 + opening + 1.2*broad.r + 0.45*clouds.b);
    float dust = exp(-dustY*dustY/0.090) * max(0.0,1.19+1.6*clouds.g+1.3*front.b);
    dust += exp(-second*second/0.028)*smoothstep(-0.18,0.22,broad.g)*(0.58+0.43*form.y);
    vec3 veil = diskColor(0.35+0.55*form.w)*exp(-0.30*ridge*ridge)*0.042;
    column = max(0.0,dust)*disk;
    return along*(veil + light*transmitted(column));
}

vec3 edgeOnGalaxy(vec2 p, float radius, float angle, float seed, vec4 form, float pixelSize, out float column) {
    column = 0.0;
    vec2 axis = vec2(cos(angle), sin(angle));
    vec2 q = vec2(dot(p,axis),dot(p,vec2(-axis.y,axis.x))) / radius;
    float x = abs(q.x);
    if (x>2.1 || abs(q.y)>1.1) return vec3(0.0);
    float warp = form.z*q.x*smoothstep(0.23,1.40,x)*0.24;
    float y = q.y-warp;
    float tilt = sin(seed*1.73);
    float height = (mix(0.065,0.18,form.x)+0.050*abs(tilt))*(1.0+0.28*x);
    float extent = 1.0-smoothstep(1.25,2.10,x);
    vec2 uv = vec2(q.x*0.16, y*0.51) + fract(seed*vec2(0.231,0.373));
    vec2 clouds = Texel(cloudField,uv).rg-0.5;
    float young = form.w;
    // Disco exponencial con perfil vertical sech², evaluado sin cosh.
    float ez = exp(-2.08*abs(y)/height);
    float vertical = 4.0*ez/((1.0+ez)*(1.0+ez));
    float disk = exp(-1.94*x)*(1.0+0.90*x)*vertical;
    float thickDisk = exp(-2.6*length(vec2(q.x,y/(0.24+0.79*height))));
    float bulgeScale = 0.09 + 0.33*form.y;
    vec2 b = abs(q)*vec2(0.83,1.12);
    float bulgeRadius = mix(length(b),sqrt(sqrt(dot(b*b,b*b))),form.y);
    float bulge = exp(-2.2*bulgeRadius/bulgeScale);
    vec3 lanes = Texel(cloudField,turn(uv*3.6)+0.12*clouds).rgb-0.5;
    float associations = smoothstep(0.05,0.34,clouds.g+0.55*lanes.r)*young;
    vec3 light = diskColor(young)*disk*(0.49+0.42*clouds.g);
    light += vec3(0.55,0.73,1.0)*disk*associations*0.28;
    float stars = Texel(cloudField,turn(q)*0.82+fract(seed*0.383)+0.045*clouds).a;
    light += vec3(0.82,0.82,0.88)*stars*disk*(0.35+0.85*associations);
    light += vec3(0.86,0.72,0.61)*thickDisk*(0.12+0.36*form.y);
    light += vec3(1.0,0.83,0.64)*bulge*(0.52+0.56*form.y);
    float lane = y/height - tilt*(0.22+0.38*exp(-2.0*x)) - 0.58*clouds.r - 0.36*lanes.g;
    // Al perder resolución, el carril se ensancha y su contraste baja en proporción.
    float width = 0.20+0.20*young;
    float footprint = pixelSize/(radius*height);
    float filtered = sqrt(width*width+footprint*footprint);
    float opacity = exp(-lane*lane/(filtered*filtered))*width/filtered;
    float spur = lane - 0.52 - 1.3*lanes.b;
    opacity += 0.49*exp(-spur*spur/(filtered*filtered))*width/filtered*smoothstep(-0.04,0.23,clouds.g);
    float dust = opacity*exp(-1.28*x)*(0.42+1.60*young);
    column = dust*extent;
    float halo = exp(-5.0*length(q*vec2(0.77,1.32)));
    vec3 radiance = light*(0.08+0.92*transmitted(dust)) + vec3(0.16,0.14,0.13)*halo;
    float peak = max(radiance.r,max(radiance.g,radiance.b));
    if (peak>0.72) radiance *= (0.72+0.26*(1.0-exp(-(peak-0.72)/0.26)))/peak;
    return extent*(1.0-smoothstep(0.76,1.10,abs(q.y)))*radiance;
}

vec3 galaxy(vec2 p, float radius, float angle, float seed, vec4 form, vec4 shape, float pixelSize, out float column) {
    column = 0.0;
    if (dot(p,p)>6.25*radius*radius) return vec3(0.0);
    if (shape.x<0.5) return edgeOnGalaxy(p,radius,angle,seed,form,pixelSize,column);
    vec2 axis = vec2(cos(angle),sin(angle));
    vec2 q = vec2(dot(p,axis),dot(p,vec2(-axis.y,axis.x)))/radius;
    vec2 plane = vec2(q.x,q.y/shape.y);
    float r = length(plane);
    float extent = 1.0-smoothstep(1.35,2.4,r);
    float bulgeR = length(q*vec2(0.96,1.24));
    vec3 nucleus = mix(vec3(1.0,0.74,0.50),vec3(1.0,0.91,0.77),form.x);
    if (shape.x>2.5) {
        // Un esferoide viejo tiene un núcleo concentrado y una envolvente extensa.
        float envelope = exp(-2.25*pow(r,0.77+0.20*form.y));
        float core = exp(-bulgeR/(0.055+0.115*form.y));
        vec3 giants = mix(vec3(0.89,0.61,0.43),vec3(0.82,0.77,0.70),form.w);
        return extent*(giants*envelope*0.71 + nucleus*core*0.44);
    }
    float bulge = exp(-bulgeR/(0.085+0.11*form.y));
    vec3 coreLight = nucleus*bulge*(0.55+0.20*form.y);
    if (r>=2.4) return coreLight;

    vec2 phase = fract(seed*vec2(0.173,0.367));
    vec3 broad = Texel(cloudField,plane*0.19+phase).rgb-0.5;
    // Coordenadas afines: la selección de mip no depende de qué pares de
    // píxeles atravesó la cámara. La distorsión se aplica a los brazos después.
    vec4 detail = Texel(cloudField,turn(plane)*0.76+phase);
    vec3 clumps = Texel(cloudField,plane*1.83+phase.yx).rgb-0.5;
    bool barred = shape.x>1.5;
    float start = barred ? 0.29+0.17*form.y : 0.10+0.07*form.y;
    vec2 barAxis = vec2(cos(seed),sin(seed));
    vec2 bar = vec2(dot(plane,barAxis),dot(plane,vec2(-barAxis.y,barAxis.x)));
    float theta = r>0.00001 ? atan(bar.y,bar.x) : 0.0;
    // Cada brazo de una barrada nace de un extremo de la barra. El ruido
    // dobla y fragmenta la cresta en el plano del disco antes de proyectarla.
    float twist = shape.z*log((max(r,start)+0.25)/(start+0.25));
    float distort = smoothstep(start,start+0.43,r)*(0.29*sin(theta+seed)+0.96*broad.r+0.23*(detail.g-0.5));
    float armPhase = shape.w*(theta-twist+distort);
    float crest = 0.5+0.5*cos(armPhase);
    float inner = smoothstep(start*0.64,start*1.24,r);
    float arm = mix(crest*crest*crest,crest,0.28+0.58*broad.b)*inner;
    float dustCrest = 0.5+0.5*cos(armPhase-sign(shape.z)*(0.65+0.31*broad.b));
    float dust = dustCrest*dustCrest*dustCrest*dustCrest*inner;
    float footprint = pixelSize/(radius*shape.y);
    float resolved = smoothstep(0.65,2.5,max(r,start)/(shape.w*max(footprint,0.0001)));
    arm = mix(0.31*inner,arm,resolved);
    dust *= resolved;

    float population = form.w;
    float disk = exp(-(1.38+0.52*form.y)*r)*extent;
    float cloud = clamp(0.73+1.55*broad.g+0.92*(detail.g-0.5)+0.38*clumps.r,0.12,1.55);
    vec3 oldDisk = mix(vec3(0.75,0.57,0.42),vec3(0.68,0.67,0.72),population);
    vec3 associations = mix(vec3(0.93,0.78,0.65),vec3(0.46,0.70,0.98),population);
    vec3 light = oldDisk*disk*(0.23+0.18*cloud);
    light += associations*disk*arm*cloud*(0.52+0.71*population);
    // Los nudos rosados sólo aparecen en concentraciones del brazo activo.
    float knots = smoothstep(0.61,0.84,detail.b+0.52*clumps.g)*smoothstep(0.45,0.91,cloud);
    light += vec3(1.0,0.41,0.56)*knots*disk*arm*population*0.68;
    light += vec3(0.88,0.90,1.0)*detail.a*disk*(0.12+0.91*arm)*resolved;
    if (barred) {
        vec2 barR = bar/vec2(start*1.05,0.084+0.04*form.x);
        light += nucleus*exp(-1.7*dot(barR,barR))*0.39;
    }
    column = dust*cloud*exp(-1.05*r)*(0.55+1.05*population);
    return light*transmitted(column)+coreLight*transmitted(0.30*column);
}

// Una marea desplaza más el material exterior del lado que mira a la compañera.
vec2 tidalProjection(vec2 p, vec2 axis, float radius, float bend) {
    if (dot(p,p)>9.0*radius*radius) return p;
    vec2 normal = vec2(-axis.y,axis.x);
    float along = dot(p,axis)/radius;
    float across = dot(p,normal)/radius;
    float pull = smoothstep(0.08,1.25,along)*exp(-1.35*across*across);
    return p-radius*pull*(0.35*abs(bend)*axis+0.22*bend*normal);
}

// La banda cercana comparte gas y polvo con las franjas del cielo. En un par
// visible tiene un borde finito y su extremo cercano se levanta hacia la compañera.
vec3 disturbedBand(vec2 q, vec2 drift, vec4 encounter, float passage, float seed, vec4 form, out float column) {
    column = 0.0;
    if (abs(q.x)>2.1 || abs(q.y)>1.65) return vec3(0.0);
    float side = q.x*sign(encounter.x);
    float lift = smoothstep(0.16,1.56,side);
    float warp = encounter.y*(passage==1.0 ? 0.65 : 0.97)*lift;
    warp -= 0.19*encounter.y*smoothstep(0.44,1.72,-side);
    float y = (q.y-warp)/(1.0+0.50*lift);
    float taper = (1.0-smoothstep(0.82,2.10,abs(q.x)))*(1.0-smoothstep(0.53,1.0,abs(y)));
    if (taper<=0.0) return vec3(0.0);
    float origin = 295.0*sin(seed);
    float centerY = sin(origin/370.0+seed)*form.z*mix(40.0,112.0,form.x);
    vec2 field = vec2(origin+q.x*610.0,y*505.0+centerY);
    vec3 band = galacticBand(field,drift,seed,form,column);
    column *= taper;
    float core = exp(-6.5*length(vec2(q.x,1.65*y)));
    vec3 bulge = vec3(0.86,0.70,0.55)*core*(0.42+0.24*form.y)*transmitted(0.65*column);
    return taper*(0.84*band+bulge);
}

// El material sale por el plano de su disco. La misma cola se proyecta casi
// recta si la vemos de canto y se abre en abanico al ver el disco de frente.
vec3 tidalTail(vec2 p, vec2 toward, float angle, float ratio, float bend, float passage, float seed, float young) {
    if (dot(p,p)>18.5) return vec3(0.0);
    vec2 major = vec2(cos(angle),sin(angle));
    major *= dot(major,toward)>0.0 ? -1.0 : 1.0;
    vec2 axis = normalize(mix(major,-toward,0.84*ratio));
    vec2 q = vec2(dot(p,axis),dot(p,vec2(-axis.y,axis.x)));
    float extent = (passage==1.0 ? 2.45 : 3.75)*(0.88+0.20*fract(0.73*seed));
    float u = q.x/extent;
    if (u<=0.0 || u>=1.0) return vec3(0.0);
    float center = bend*(0.13+1.75*ratio)*u*u*(1.5+u);
    float width = 0.072+u*(0.08+0.22*ratio);
    if (abs(q.y-center)>4.6*width+0.11) return vec3(0.0);
    vec2 phase = fract(seed*vec2(0.233,0.371));
    vec3 grain = Texel(cloudField,q*0.23+phase).rgb-0.5;
    float v = (q.y-center-0.15*grain.r)/width;
    float spray = exp(-0.33*v*v);
    float fil = v-0.78*grain.g;
    float spine = exp(-2.7*fil*fil);
    float fork = v+(0.45+1.7*u+1.2*grain.r)*sign(bend);
    spine += 0.48*exp(-3.2*fork*fork)*smoothstep(0.18,0.52,u)*(0.76+grain.b);
    float fade = smoothstep(0.035,0.21,u)*(1.0-smoothstep(0.34,1.0,u));
    float clusters = smoothstep(0.01,0.25,grain.b)*young;
    vec3 old = mix(vec3(0.24,0.20,0.17),vec3(0.17,0.20,0.27),young);
    return fade*(old*spray*(0.36+0.50*grain.g)+vec3(0.28,0.36,0.49)*spine*(0.23+0.55*clusters));
}

vec3 tidalBridge(vec2 p, vec4 encounter, float passage, float seed, float young) {
    vec2 axis = encounter.xy;
    vec2 q = vec2(dot(p,axis),dot(p,vec2(-axis.y,axis.x)));
    float separation = encounter.z;
    if (q.x<=0.0 || q.x>=separation || abs(q.y)>1.5) return vec3(0.0);
    float bend = encounter.w;
    float t = q.x/separation;
    float arch = 4.0*t*(1.0-t);
    vec2 phase = fract(seed*vec2(0.73,0.23));
    vec3 clouds = Texel(cloudField,q*0.24+phase).rgb-0.5;
    vec3 ripples = Texel(cloudField,turn(q)*0.74+phase.yx).rgb-0.5;
    float bridgeY = q.y-arch*(0.48*bend*min(1.0,separation)+0.23*clouds.r);
    float width = (passage==3.0 ? 0.17 : 0.075)+0.15*(1.0-arch)+0.064*clouds.b;
    float crossBridge = bridgeY/width;
    float bridge = (0.68*exp(-crossBridge*crossBridge)+0.32*exp(-0.16*crossBridge*crossBridge))*arch;
    float knots = clamp(0.82+1.14*clouds.g+0.64*ripples.r,0.32,1.5);
    float youngClusters = young*smoothstep(0.04,0.29,clouds.g+0.58*ripples.b);
    vec3 stars = mix(vec3(0.23,0.20,0.20),vec3(0.21,0.29,0.43),youngClusters);
    return bridge*knots*stars*(passage==2.0 ? 0.69 : 1.0);
}

vec3 interactingSystem(vec2 p, vec2 drift, float s, vec4 e, float passage, bool band,
                       vec4 form, vec4 companionForm, vec4 shape, vec4 companionShape, vec4 layoutData, float pixelSize) {
    float radius = band ? 143.0+48.0*fract(s) : layoutData.x;
    bool secondBand = band && companionShape.x>3.5;
    float ratio = band ? (secondBand ? 0.48+0.38*fract(2.19*s) : 0.33+0.24*fract(2.19*s)) : layoutData.y/radius;
    vec2 q = p/radius;
    if (band) q += 0.43*e.xy*e.z;
    vec2 partnerQ = (q-e.xy*e.z)/ratio;
    if (dot(q,q)>18.5 && dot(partnerQ,partnerQ)>18.5) return vec3(0.0);
    float mainAngle = band ? 0.0 : 0.31*sin(s);
    float partnerAngle = 1.5*sin(s*2.1);
    vec2 primary = tidalProjection(q,e.xy,1.0,e.w);
    vec2 secondary = tidalProjection(partnerQ,-e.xy,1.0,-e.w);
    float primaryDust,secondaryDust;
    vec3 a;
    if (band) a = disturbedBand(primary,drift,e,passage,s,form,primaryDust);
    else a = galaxy(primary*radius,radius,mainAngle,s,form,shape,pixelSize,primaryDust);
    float smallRadius = radius*ratio;
    vec3 b;
    if (secondBand) {
        vec2 axis = vec2(cos(partnerAngle),sin(partnerAngle));
        vec2 normal = vec2(-axis.y,axis.x);
        vec2 local = vec2(dot(secondary,axis),dot(secondary,normal));
        vec4 other = vec4(-dot(e.xy,axis),-dot(e.xy,normal),e.z/ratio,-e.w);
        vec2 slip = ratio*vec2(dot(drift,axis),dot(drift,normal));
        b = 0.88*disturbedBand(local,slip,other,passage,s+5.0,companionForm,secondaryDust);
    } else {
        b = 0.84*galaxy(secondary*smallRadius,smallRadius,partnerAngle,s+5.0,companionForm,companionShape,pixelSize,secondaryDust);
    }
    vec3 debris = tidalTail(q,e.xy,mainAngle,band ? 0.10 : shape.y,e.w,passage,s,form.w)
                + 0.81*tidalTail(partnerQ,-e.xy,partnerAngle,companionShape.y,-e.w,passage,s+5.0,companionForm.w)
                + tidalBridge(q,e,passage,s,(form.w+companionForm.w)*0.5);
    if (passage==3.0) {
        // En una fusión queda una envolvente estelar ancha alrededor de ambos
        // núcleos. Sólo las zonas de solapamiento del gas encienden cúmulos.
        vec2 mid = q-0.5*e.z*e.xy;
        vec2 m = vec2(dot(mid,e.xy),dot(mid,vec2(-e.y,e.x)));
        float r2 = dot(m*m,vec2(1.35,3.4));
        if (r2<3.24) {
            vec3 clouds = Texel(cloudField,turn(q)*0.49+fract(s*0.327)).rgb;
            float veil = exp(-1.8*r2)*(1.0-smoothstep(1.0,3.24,r2));
            debris += vec3(0.13,0.107,0.094)*veil*(0.38+0.90*clouds.r);
            float overlap = min(dot(a,vec3(0.30,0.54,0.16)),dot(b,vec3(0.30,0.54,0.16)));
            float gas = clamp(primaryDust+secondaryDust,0.0,1.0);
            float clumps = smoothstep(0.50,0.77,clouds.b)*gas*overlap;
            debris += mix(vec3(0.68,0.76,0.96),vec3(0.97,0.53,0.56),clouds.g)*clumps;
        }
    }
    // Un carril de polvo sólo apaga luz situada detrás de su propio disco.
    bool primaryInFront = fract(0.73*s)<0.5;
    vec3 front = primaryInFront ? a : b;
    vec3 back = primaryInFront ? b : a;
    float column = primaryInFront ? primaryDust : secondaryDust;
    vec3 light = front+(back+debris)*transmitted(0.72*column);
    float peak = max(light.r,max(light.g,light.b));
    if (peak>0.78) light *= (0.78+0.21*(1.0-exp(-(peak-0.78)/0.21)))/peak;
    return light;
}

]] .. require('src.shaders.deep_space_objects') .. [[

vec4 effect(vec4 color, Image tex, vec2 uv, vec2 screen) {
    float deep = 1.0;
    for (int k=0; k<4; k++) {
        vec4 node = footprints[k];
        if (node.z > 0.0) {
            vec2 corner = vec2(mod(float(k),2.0),floor(float(k)*0.5));
            vec2 d = chunkDelta(uv-corner);
            float r = length(vec2(dot(d,node.xy), dot(d,vec2(-node.y,node.x))/node.w));
            deep = min(deep, smoothstep(coreRadius,node.z,r));
        }
    }
    if (deep <= 0.0) return vec4(0.0);
    vec3 light = vec3(0.0);
    for (int k=0; k<2; k++) {
        if (visibility[k] <= 0.0) continue;
        float pixelSize = view.z*scene[k].w;
        vec2 p = (screen-view.xy)*pixelSize + sceneFrame[k].zw;
        vec2 axis = sceneFrame[k].xy;
        p = vec2(dot(p,axis),dot(p,vec2(-axis.y,axis.x)));
        float s = scene[k].y;
        bool band = scene[k].x<1.5;
        float column;
        if (passages[k]>0.0) {
            light += visibility[k]*interactingSystem(p,dustDrift[k],s,encounters[k],passages[k],band,
                       profiles[k*2],profiles[k*2+1],morphologies[k*2],morphologies[k*2+1],galaxyLayouts[k],pixelSize);
        } else if (band) {
            light += visibility[k]*galacticBand(p,dustDrift[k],s,profiles[k*2],column);
        } else {
            vec4 layoutData = galaxyLayouts[k];
            float radius = layoutData.x;
            float kind = scene[k].x;
            vec4 form = profiles[k*2];
            vec4 shape = morphologies[k*2];
            vec2 q = p/radius;
            float pixel = pixelSize/radius;
            if (kind==3.0) {
                light += visibility[k]*globularCluster(q,s,form,pixel);
                continue;
            }
            vec3 group = galaxy(p,radius,0.31*sin(s),s,form,shape,pixelSize,column);
            if (kind==4.0) group += stellarShells(q,s,form,pixel);
            if (kind==5.0) group += opticalJet(q,shape,s,form,pixel)*max(vec3(0.0),1.0-group);
            if (kind==6.0) group += lensedSource(q,s,form,pixel);
            if (scene[k].z > 0.5) {
                vec3 partner = 0.48*galaxy(p-layoutData.zw,layoutData.y,1.5*sin(s*2.1),s+5.0,profiles[k*2+1],morphologies[k*2+1],pixelSize,column);
                group += partner*(vec3(1.0)-0.65*min(group,vec3(1.0)));
            }
            light += visibility[k]*group;
        }
    }
    return vec4(vec3(0.009,0.013,0.023) + light, 0.93*deep*color.a);
}
]]
