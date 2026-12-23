// Offline orthographic reliefs. From the project root, with libwebp installed:
// c++ -std=c++17 -O3 tool/clay/render.cpp $(pkg-config --cflags --libs libwebp) -o /tmp/clay && /tmp/clay
#include <webp/encode.h>
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <fstream>
#include <vector>

namespace {
using namespace std;
double sq(double v) { return v*v; }
double mix(double a, double b, double t) { return a+(b-a)*t; }
double randomAt(int x, int y) {
    uint32_t a = x*0xcd4527a5u + y*0x899598f7u;
    a = (a ^ (a>>16))*0x7feb352du;
    a = (a ^ (a>>15))*0x846ca68bu;
    return (a ^ (a>>16))/2147483648. - 1;
}
double noise(double x, double y) {
    int i=floor(x), j=floor(y);
    double u=x-i, v=y-j;
    u=u*u*(3-2*u); v=v*v*(3-2*v);
    return mix(mix(randomAt(i,j),randomAt(i+1,j),u),
               mix(randomAt(i,j+1),randomAt(i+1,j+1),u),v);
}
double grain(double x, double y) {
    double u=x+4*noise(x/17,y/17)+16*noise(x/59,y/59);
    double v=y+.45*x+7*noise(x/19,y/17)+27*noise(x/59,y/54);
    return noise(u/3,v/.89)*.48 + noise(x/.6,y/.6)*.46 +
           noise(u/8,v/2.2)*.24 + noise(x/8,y/8)*.19;
}

struct Pixel { double depth=-100; int color=0; };
struct Point { double x,y,r; };
struct Relief {
    static constexpr int scale=3;
    int w,h;
    double left,top;
    vector<Pixel> pixels;
    Relief(int width,int height,double x=0,double y=0):
        w(width*scale),h(height*scale),left(x),top(y),pixels(w*h) {}

    // Sweep a round tool with varying pressure. Overlapping strokes at
    // equal height fuse; higher layers cast contact shadows on lower ones.
    void stroke(int color, double z, initializer_list<Point> points,
                double roundness=1) {
        Point a=*points.begin();
        for (auto b:points) {
            double dx=b.x-a.x,dy=b.y-a.y, r=max(a.r,b.r)+1;
            int x0=max(0,int((min(a.x,b.x)-left-r)*scale));
            int x1=min(w,int((max(a.x,b.x)-left+r)*scale)+1);
            int y0=max(0,int((min(a.y,b.y)-top-r)*scale));
            int y1=min(h,int((max(a.y,b.y)-top+r)*scale)+1);
            for(int j=y0;j<y1;j++) for(int i=x0;i<x1;i++) {
                double x=(i+.5)/scale+left-a.x,y=(j+.5)/scale+top-a.y;
                double t=clamp((x*dx+y*dy)/max(.001,dx*dx+dy*dy),0.,1.);
                double radius=mix(a.r,b.r,t);
                double d=(sq(x-t*dx)+sq(y-t*dy))/sq(radius);
                if(d>1) continue;
                double depth=z+roundness*radius*(sqrt(1-d)-1);
                auto &p=pixels[j*w+i];
                if(depth>p.depth) p={depth,color};
            }
            a=b;
        }
    }

    void write(string name, bool texture=false) {
        vector<uint8_t> rgba(4*w*h);
        for(int j=0;j<h;j++) for(int i=0;i<w;i++) {
            int k=j*w+i;
            auto p=pixels[k];
            if(!texture && !p.color) continue;
            double x=left+double(i)/scale, y=top+double(j)/scale;
            double g=grain(x,y), light=1, dust=0;
            if(texture) {
                p.color=0x808080;
                // Periodic edges for the dashboard and settings backgrounds.
                double u=pow(double(i)/w,4), v=pow(double(j)/h,4);
                double X=x-double(w)/scale,Y=y-double(h)/scale;
                dust=48*mix(mix(g,grain(X,y),u),mix(grain(x,Y),grain(X,Y),u),v);
            } else {
                auto sample=[&](int dx,int dy) {
                    if(i+dx<0 || i+dx>=w || j+dy<0 || j+dy>=h) return -100.;
                    return pixels[k+dy*w+dx].depth;
                };
                auto slope=[&](double a,double b) {
                    if(a>p.depth+2) a=p.depth;
                    if(b>p.depth+2) b=p.depth;
                    return clamp((a-b)*scale/4,-3.,3.);
                };
                double nx=slope(sample(-2,0),sample(2,0)), ny=slope(sample(0,-2),sample(0,2));
                double nz=1/sqrt(1+nx*nx+ny*ny);
                double lambert=(.7-.35*nx-.85*ny)*nz;
                double ao=0;
                for(int d:{4,10,20,40}) {
                    for(auto [dx,dy]:{pair{-d,0},{0,-d},{d,0},{0,d},{-d,-d},{d,-d}}) {
                        ao+=clamp((sample(dx,dy)-p.depth-1)*scale/d,0.,1.)*(dy<0?1.4:.6);
                    }
                }
                light=(.78+.31*lambert)*exp(-.046*ao);
                dust=13*g + 2.8*randomAt(i,j)+16*max(0.,lambert-.76)*3 +
                     14*sq(1-nz)*clamp(-ny,0.,1.);
            }
            for(int c=0;c<3;c++) {
                int channel=(p.color>>(16-8*c))&255;
                rgba[k*4+c]=clamp(channel*light+dust,0.,255.);
            }
            rgba[k*4+3]=255;
        }
        uint8_t* out=nullptr;
        auto bytes=WebPEncodeRGBA(rgba.data(),w,h,w*4,texture?87:96,&out);
        if(!bytes) throw runtime_error("WebP encode failed");
        ofstream file("assets/clay/"+name+".webp",ios::binary);
        file.write(reinterpret_cast<char*>(out),bytes);
        if(!file) throw runtime_error(name);
        WebPFree(out);
    }
};

void scooter(bool warm) {
    Relief s(480,380,200,265);
    int body=warm?0xd94b3e:0x8281b1, cream=0xefd9bf, tire=warm?0x3b3029:0x393537;
    auto wheel=[&](double x,double y,double r) {
        s.stroke(tire,10,{{x,y-2,r},{x,y+2,r}},.30);
        // Roll the sidewall around the hub.
        for(int i=0;i<64;i++) {
            auto rim=[&](int n){
                double a=n*6.2831853/64;
                return Point{x+(r-14)*cos(a),y+(r-12)*sin(a),14};
            };
            s.stroke(tire,13,{rim(i),rim(i+1)},.70);
        }
        s.stroke(cream,21,{{x-1,y,22.8},{x+1,y,23.3}},.58);
    };
    wheel(270,582,48.5);
    wheel(622,586,47.5);
    s.stroke(body,20,{{216,559,6},{225,550,7.8},{235,537,9.6},{246,528,10.1},
        {259,523,11.4},{272,521,11.6},{284,522,11.8},{296,526,11.7},{306,533,11},
        {315,542,10.5},{322,554,10},{327,568,9.5}});
    s.stroke(cream,27,{{214,545,4.6},{218,538,6},{226,530,4}});
    s.stroke(body,18,{{574,584,3.4},{576,565,4},{582,550,5},{592,540,6},
        {605,534,7},{620,532,7.4},{634,533,7.6},{645,536,7},{655,541,6},{661,544,4}});
    s.stroke(body,25,{{562,298,12},{600,471,13.6}});
    s.stroke(cream,28,{{576,288,13},{626,285,13.4}});
    s.stroke(body,34,{{556,290,16.8},{573,289,16.9}});
    s.stroke(cream,35,{{501,293,13.2},{540,290,13.4}});
    s.stroke(body,31,{{287,582,11.8},{310,581,16.5},{370,580,17.4},{520,579,17},
        {535,578,16.9},{544,575,16.6},{550,570,16},{556,560,15},{565,542,14.3},
        {575,525,14},{585,512,14.6},{601,499,17.5}});
    s.stroke(body,28,{{605,515,14},{617,573,10.6}});
    s.stroke(body,35,{{604,486,21},{613,506,21.8}});
    s.stroke(cream,41,{{624,489,7.7},{629,512,7.5}});
    s.stroke(cream,39,{{589,476,7.7},{617,469,7.5}});
    s.write(warm?"poppy":"iris");
}

// Independently placeable hand-rolled numerals, decimal point and unit.
// Their colour is applied by the panel so the palette can animate.
void numerals() {
    Relief strip(14*100,116);
    auto roll=[&](int n,initializer_list<Point> path) {
        strip.left=-100*n;
        strip.stroke(0x888888,30,path,.92);
    };
    auto loop=[&](int n,double cy,double ry,double rx,double r) {
        for(int i=0;i<56;i++){
            auto at=[&](int k){
                double t=k*6.2831853/56;
                return Point{50+rx*cos(t),cy+ry*sin(t),r+.42*sin(t*3)};
            };
            roll(n,{at(i),at(i+1)});
        }
    };
    loop(0,58,38,27,15);
    roll(1,{{37,34,14.7},{59,21,15.9},{60,32,17},{60,93,17}});
    roll(2,{{26,31,15},{37,23,15},{42,21,15},{49,20,15},{56,21,15},{61,23,15},{71,29,15},{75,37,15},
        {74,46,15},{69,54,15},{28,89,15},{26,95,14},{76,95,14.3}});
    roll(3,{{28,27,14},{46,20,14},{61,21,14},{72,28,14},{73,37,14},{68,46,14},
        {47,55,14},{64,58,14},{74,66,14},{77,76,14},{74,86,14},{65,93,14},
        {51,96,14},{39,95,14},{26,89,14}});
    roll(4,{{66,95,15},{66,20,15},{59,20,14},{22,69,14},{80,69,13}});
    roll(5,{{73,21,14},{33,21,14},{29,54,14},{49,50,14},{61,51,14},{72,58,14},
        {77,68,14},{76,79,14},{69,90,14},{56,96,14},{41,96,14},{25,89,14}});
    for(int n:{6,9}) {
        loop(n,n==9?42:74,24.6,26,14.2);
        if(n==9) roll(n,{{75,41,15},{76,55,15},{72,74,15},{65,86,15},{55,93,15},
            {42,96,14.5},{29,92,14}});
        else roll(n,{{25,75,15},{24,59,15},{29,40,15},{37,27,15},{49,21,15},
            {62,20,14.5},{70,23,14}});
    }
    roll(7,{{25,21,15},{75,21,15},{75,25,15},{41,95,16}});
    loop(8,36,18,22,13.4);
    loop(8,77,20,26,14);
    roll(10,{{50,93,17.5}});
    roll(11,{{39,51,7.8},{39,96,7.8}});
    roll(11,{{63,68,7.6},{46,83,7.6},{64,96,7.6}});
    roll(12,{{22,96,7.5},{22,68,7.5}});
    roll(12,{{22,80,7.5},{25,74,7.5},{30,69,7.5},{36,68,7.5},{42,69,7.5},{47,73,7.5},{49,79,7.5},{49,96,7.5}});
    roll(12,{{49,80,7.5},{52,74,7.5},{57,69,7.5},{63,68,7.5},{69,69,7.5},{74,73,7.5},{76,79,7.5},{76,96,7.5}});
    roll(13,{{26,61,10},{74,61,10}});
    strip.write("figures");
}
}
int main() {
    scooter(false);
    scooter(true);
    numerals();
    Relief(256,256).write("grain",true);
}
