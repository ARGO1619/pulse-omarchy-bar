#version 440
// Rebuild with /usr/lib/qt6/bin/qsb --glsl "100 es,120,150" -o Prism.frag.qsb Prism.frag
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float phase;
    float intensity;
    float pattern;
    float reverseX;
    float cornerPx;
    vec2 surface;
    vec4 primary;
    vec4 secondary;
    vec4 glint;
} ub;

const float PI = 3.14159265;
float seed(float id) {
    vec3 p = fract(vec3(id)*vec3(.1031,.1030,.0973));
    p += dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}
float bell(float x) { return exp2(-x*x); }
float glow(vec2 p, vec2 radius) {
    vec2 d=p/radius;
    return exp2(-dot(d,d));
}
float thread(float d) { return .55*bell(d/1.05)+.29*bell(d/4.)+.16*bell(d/11.); }
void main() {
    vec2 uv=qt_TexCoord0;
    uv.x=mix(uv.x,1.-uv.x,ub.reverseX);
    vec2 size=max(ub.surface,vec2(1.));
    vec2 p=(uv-.5)*size;
    float x=uv.x, y=uv.y, w=size.x, h=size.y;
    float radius=min(ub.cornerPx,min(w,h)*.5);
    vec2 inset=abs(p)-size*.5+radius;
    float inside=radius-length(max(inset,0.))-min(max(inset.x,inset.y),0.);
    float mask=smoothstep(.0,1.35,inside);
    float t=clamp(ub.phase,0.,1.);
    float e=mix(t,smoothstep(0.,1.,t),.42);
    float env=smoothstep(.00,.24,t)*(1.-smoothstep(.76,1.,t));
    float mode=ub.pattern;
    // Tonal layers are all derived from the active accent.
    float a=0., b=0., c=0.;
    if (mode<1.5) { // polished glass, narrow trailing reflections
        float d=(x+(.5-y)*.06+ .19-1.38*e)*w;
        a=.37*bell(d/54.)+.14*bell((d+80.)/26.);
        b=.2*bell((d-32.)/11.);
        c=.42*bell(d/5.)+.23*bell((d+66.)/1.6);
    } else if (mode<2.5) { // two counter-rotating comets crossing on curved paths
        for(int i=0;i<2;++i) {
            float dir=i==0 ? 1. : -1.;
            float u=.5+dir*(x-.5);
            float head=1.18*e-.09;
            float d=(head-u)*w;
            float z=p.y-dir*h*(.27*sin(PI*2.*u+.6*t)-.08*cos(4.*PI*u));
            float trail=smoothstep(-6.,2.,d)*bell(d/(.26*w));
            float beam=.75*thread(z)*trail+.54*glow(vec2(d,z),vec2(45.,13.));
            if(i==0) a+=beam; else b+=beam;
            c+=glow(vec2(d,z),vec2(12.,2.2))+.64*glow(vec2(d,z),vec2(2.,10.));
        }
        c+=.55*bell((t-.5)*17.)*glow(p,vec2(52.,15.));
    } else if(mode<3.5) { // centre-out VU with detached peaks
        float n=floor(w/9.), id=floor(x*n);
        float f=abs(fract(x*n)-.5);
        float swell=bell((abs(x-.5)-.66*e)*4.3);
        float amp=h*swell*(.09+.34*seed(id))*(.8+.2*sin(t*19.+id));
        float d=abs(p.y)-amp;
        a=.64*(1.-smoothstep(1.45,2.85,length(vec2(max(0.,d+1.6),f*9.))));
        b=.26*swell*bell(p.y/20.);
        c=.65*swell*glow(vec2(f*9.,d-3.),vec2(1.68,1.15));
    } else if(mode<4.5) { // sparks lifted at different depths
        for(int i=0;i<3;++i) {
            float layer=float(i);
            float q=(p.x+sin(t*3.+layer)*13.)/(17.+layer*9.);
            float id=floor(q)+layer*57.;
            vec2 d=vec2((fract(q)-.5)*(17.+layer*9.),(y-1.18+t*(.85+seed(id)*.6)+.4*(seed(id+92.)-.5))*h);
            float fl=.4+.6*bell((e-seed(id+8.))*7.);
            a+=.34*glow(d,vec2(5.,6.))*fl;
            c+=glow(d,vec2(.95+layer*.38,1.4+layer*.4))*fl;
        }
    } else if(mode<5.5) { // travelling optical scanner, afterglow and sampled lattice
        float d=(x+.12-1.24*e)*w-(y-.5)*11.-2.*sin(y*PI);
        float trail=(1.-smoothstep(-3.,3.,d))*bell(d/96.);
        vec2 cell=(fract(uv*size/6.)-.5)*6.;
        a=.34*trail+.36*bell(d/14.);
        b=.45*trail*glow(cell,vec2(1.05))+.22*bell((d+28.)/4.);
        c=.67*bell(d/1.15)+.8*glow(vec2(d,p.y-sin(e*PI*3.)*.28*h),vec2(25.,2.));
    } else if(mode<6.5) { // aurora
        float z=y-.35-.2*sin(8.*x+5.*e)-.16*sin(x*15.-3.*e);
        float f=.5+.5*cos(x*62.+6.*e+3.*sin(x*14.-e*4.));
        a=(.24+.32*f)*bell(z*3.4);
        b=.44*bell((z-.27)*4.)*bell((x-e)*2.5);
        c=.22*bell(z*22.)*f;
    } else if(mode<7.5) { // elliptical sonar fronts
        float r=length(vec2(p.x,p.y*3.));
        for(int i=0;i<3;++i) {
            float d=r-(e-float(i)*.127)*.8*w;
            a+=.48*thread(d)+.21*bell((d+12.)/23.);
            c+=.21*bell(d/1.5);
        }
        b=.43*glow(p,vec2(70.,35.))*bell((t-.24)*6.);
    } else if(mode<8.5) { // diagonal meteor shower
        float q=(p.x+1.9*p.y)/54.;
        float id=floor(q);
        float d=(fract(q)-.5)*54.;
        float z=(y-1.7*e+.34+(seed(id)-.5)*1.5)*h;
        float tail=bell(z/28.)*(1.-smoothstep(0.,4.,z));
        a=.37*glow(vec2(d,z),vec2(12.,26.));
        b=.68*thread(d*.56)*tail;
        c=glow(vec2(d,z),vec2(3.2,2.1));
    } else if(mode<9.5) { // illuminated wire braid
        for(int i=0;i<6;++i) {
            float k=float(i)/5.;
            float z=p.y-h*.34*sin(x*11.-6.*e+k*2.7)*cos(3.*x+3.*e);
            float f=thread(z)*(.32+.45*bell((x-e)*5.));
            a+=(1.-k)*f; b+=k*f;
        }
    } else if(mode<10.5) { // staggered pixel mosaic
        vec2 cell=uv*size/9.;
        float r=seed(floor(cell.x)+floor(cell.y)*173.);
        vec2 s=abs(fract(cell)-.5);
        float f=bell((t-.1-.8*(.53*x+.47*r))*9.);
        float disc=1.-smoothstep(.21,.5,length(s));
        a=f*disc*.68*(1.-r);
        b=f*r*.6*disc; c=f*f*r*r*.35*disc;
    } else if(mode<11.5) { // fan of refracted light
        float u=p.x/(h*.84+p.y)-mix(-3.,3.,e);
        float d=atan(u);
        float f=.5+.5*cos(24.*d-5.*t);
        a=.63*f*f*bell(d*1.1)*(1.-.6*y);
        b=.44*(1.-f)*bell((d-.62)*2.3);
        c=.45*bell(d*32.);
    } else if(mode<12.5) { // eclipse
        float r=length(vec2((x-.5)*h*3.4,p.y));
        float d=r-h*(.11+.77*e);
        a=.55*bell(d/9.);
        b=.35*bell((d-18.)/23.);
        c=.63*bell(d/1.6)+.45*bell((e-.44)*10.)*glow(p,vec2(.45*w,2.1));
    } else if(mode<13.5) { // layered bokeh
        for(int i=0;i<4;++i) {
            float l=float(i);
            float q=(p.x+e*(l-1.5)*48.)/(66.+l*27.);
            float id=floor(q)+36.*l;
            vec2 d=vec2((fract(q)-.5)*(66.+l*27.),p.y+.6*h*sin(63.*seed(id)+e*2.));
            float z=length(d)/(6.+seed(id+78.)*20.);
            float f=(.21*bell(z)+.16*bell((z-1.)*7.))*(.6+.4*sin(id+t*5.));
            a+=f; b+=f*l*.55;
        }
    } else if(mode<14.5) { // scanning vinyl grooves
        float r=length(vec2(p.x,p.y+.94*w));
        float d=r-.94*w;
        float f=.5+.5*cos(d*1.05-15.*e);
        a=.52*pow(f,4.)*bell((x+.1-e*1.2)*3.);
        b=.41*bell((d-50.+70.*e)/12.);
        c=.34*bell((d-50.+70.*e)/1.4);
    } else if(mode<15.5) { // waveform captured by a moving pulse
        float v=bell((x-1.36*e+.18)*6.);
        float d=p.y-.4*h*v*sin(57.*x-e*8.)*cos(22.*x);
        a=.6*thread(d)+.27*v;
        b=.45*v*thread(p.y+.55*(p.y-d));
        c=.52*v*bell(d/1.1);
    } else if(mode<16.5) { // luminous stitched perimeter
        float d=inside;
        float u=.5+.5*cos(2.*PI*(x-e)*2.+(y>.5 ? PI : 0.));
        a=(.17+.77*u)*bell((d-2.)/6.);
        b=.33*(1.-u)*bell((d-2.)/15.);
        c=u*u*bell((d-2.)/1.25);
    } else if(mode<17.5) { // falling digital code
        vec2 cell=uv*size/6.;
        float id=floor(cell.x);
        float d=(y-2.2*e+.6+seed(id)-.5)*h;
        float f=seed(id+floor(cell.y)*219.);
        vec2 s=(fract(cell)-.5)*6.;
        a=.86*glow(s,vec2(1.65,2.1))*bell(d/25.)*(1.-smoothstep(0.,4.,d))*f;
        c=glow(s,vec2(1.5,2.))*bell(d/4.);
    } else if(mode<18.5) { // expanding gate
        float edge=abs(p.x)-.57*w*smoothstep(.08,.98,t);
        a=.44*bell(edge/36.);
        b=.37*bell((edge+12.)/8.);
        c=.73*bell(edge/1.6)+.38*bell(p.y/1.3)*(1.-smoothstep(-4.,4.,edge));
    } else if(mode<19.5) { // interference of two currents
        float z=sin(x*14.+e*5.+y*3.)+.6*sin(9.*x-7.*e-y*4.);
        a=.46*bell((z-.37)*1.8);
        b=.52*bell((z+.46)*2.5);
        c=.24*bell(z*18.);
    } else if(mode<20.5) { // trace just the upper and lower rims from the centre
        float v=abs(x-.5);
        float d=(v-.55*e)*w;
        float falloff=bell(d/(.12*w));
        float z=min(y,1.-y)*h;
        a=.57*falloff*bell(z/6.);
        c=falloff*bell((z-1.6)/1.07);
        b=.29*bell((d+26.)/72.)*bell(z/2.);
    } else if(mode<21.5) { // feather-soft ripple originating at the top notch
        float r=length(vec2(p.x,h*y*2.7));
        float d=r-.66*w*e;
        a=.45*bell(d/14.)+.25*bell((d+42.)/12.);
        b=.18*bell((d+58.)/35.);
        c=.42*bell(d/1.35);
    } else if(mode<22.5) { // small drifting glints along the upper edge
        float q=abs(p.x)/23.;
        float id=floor(q);
        float age=(e-id*23./w*1.35-seed(id)*.14);
        float z=(y-age*.81)*h;
        vec2 d=vec2((fract(q)-.5)*23.,z);
        float trail=bell((age-.12)/.17);
        a=trail*.38*glow(d,vec2(4.,8.));
        c=trail*glow(d,vec2(1.45,2.1));
    } else { // a reflection grazes the bottom lip
        float d=abs(p.x)-e*w*.56;
        float z=(1.-y)*h;
        a=.71*bell(d/(.22*w))*bell(z/7.);
        c=.84*bell(d/(.11*w))*bell((z-1.5)/1.1);
    }
    float energy=max(.0001,a+b+c);
    vec3 rgb=(ub.primary.rgb*a+ub.secondary.rgb*b+ub.glint.rgb*c)/energy;
    // Keep detail along the rim, but protect the clock and labels from a wash.
    float density=1.-exp2(-energy*1.57);
    float rim=bell(inside/10.);
    float alpha=ub.qt_Opacity*env*ub.intensity*density*(.38+.32*rim+.25*density);
    alpha=mask*min(alpha,.32*ub.qt_Opacity);
    fragColor=vec4(rgb*alpha,alpha);
}
