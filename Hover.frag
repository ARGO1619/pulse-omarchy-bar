#version 440
// Widget highlights are evaluated inside the same rounded distance field.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float amount;
    float motif;
    float cornerPx;
    vec2 surface;
    vec4 tint;
} ub;
float rounded(vec2 p,vec2 halfSize,float r) {
    r=min(r,min(halfSize.x,halfSize.y));
    vec2 q=abs(p)-halfSize+r;
    return length(max(q,0.))+min(max(q.x,q.y),0.)-r;
}
float fillShape(float d) { return 1.-smoothstep(-.63,.63,d); }
float haze(float s) { return exp2(-s*s); }
void main() {
    vec2 h=max(ub.surface*.5,vec2(1.));
    vec2 p=(qt_TexCoord0-.5)*2.*h;
    float t=clamp(ub.amount,0.,1.);
    float m=ub.motif;
    vec2 box=max(vec2(.6),h-.6);
    float r=min(ub.cornerPx,min(box.x,box.y));
    float edge=rounded(p,box,r);
    float mask=fillShape(edge);
    float x=p.x/h.x, y=p.y/h.y;
    float bottom=h.y-p.y;
    float outline=haze((edge+.75)/.82);
    float wash=haze(x*1.3)*haze(y*1.1);
    float a=0.;
    if(m<.5) {
        a=.15*fillShape(rounded(p,box*(.74+.26*t),r));
    } else if(m<1.5) {
        a=.55*fillShape(rounded(vec2(p.x,bottom-2.1),vec2(min(17.,h.x*.53)*t,1.),1.));
    } else if(m<2.5) {
        a=.052+.29*outline;
    } else if(m<3.5) {
        a=0.;
    } else if(m<4.5) {
        a=.62*fillShape(length(vec2(p.x,bottom-2.7))-1.75*t);
    } else if(m<5.5) {
        a=.37*outline*haze(y*1.55)*smoothstep(.3,.82,abs(x));
    } else if(m<6.5) {
        a=.165*fillShape(rounded(p+vec2(h.x*.7*(1.-t),0.),box*vec2(.32+.68*t,1.),r));
    } else if(m<7.5) {
        a=.24*haze((1.-y)*1.14);
    } else if(m<8.5) {
        a=.165*fillShape(length(p)-length(box)*t)+.12*haze((length(p)-length(box)*t)/2.);
    } else if(m<9.5) {
        a=.32*outline*smoothstep(.1,.75,abs(x*y)*2.);
    } else if(m<10.5) {
        vec2 q=vec2(abs(p.x)-4.5,bottom-2.45);
        a=.37*fillShape(length(q)-1.12*t)+.52*fillShape(length(vec2(p.x,bottom-2.45))-1.42*t);
    } else if(m<11.5) {
        a=.08+.15*haze((x+.26*y+.96-1.42*t)*2.1);
    } else if(m<12.5) {
        a=.23*wash;
    } else if(m<13.5) {
        a=.27*outline*haze((y+.86)*1.6)+.08*haze((y+1.)*1.35);
    } else if(m<14.5) {
        a=.25*outline*haze((y-.86)*1.6)+.075*haze((y-1.)*1.35);
    } else {
        a=.10+.11*outline+.06*wash;
    }
    float alpha=ub.qt_Opacity*mask*a*t;
    fragColor=vec4(ub.tint.rgb*alpha,alpha);
}
