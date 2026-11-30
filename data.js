// ===== Slipstream — game data =====
const HW = 7.5;      // road half width (m)
const WALL = 10.5;   // barrier offset from centre line (m)

const TRACKS = [
  { id: 'harbour', name: 'Harbour Loop', ground: 0x8fbf6a,
    pts: [[0,0],[200,0],[290,30],[320,110],[280,190],[180,210],[100,170],[20,200],[-70,170],[-100,90],[-70,20]] },
  { id: 'docklands', name: 'Docklands Street', ground: 0x9aa39a, city: true,
    pts: [[0,0],[220,0],[250,25],[250,120],[225,145],[140,145],[115,170],[115,250],[90,275],[-30,275],[-55,250],[-55,25],[-30,0]] },
  { id: 'hillside', name: 'Hillside Esses', ground: 0x86b862,
    pts: [[0,0],[150,-20],[260,30],[300,120],[240,170],[260,250],[180,300],[60,260],[0,300],[-90,250],[-80,150],[-130,80],[-80,10]] },
  { id: 'coastal', name: 'Coastal Sweep', ground: 0xa6c47a,
    pts: [[0,0],[300,0],[420,60],[440,180],[360,250],[200,230],[80,280],[-60,240],[-120,120],[-80,30]] },
  { id: 'hairpin', name: 'Hairpin Heights', ground: 0x7fb15c,
    pts: [[0,0],[260,0],[300,40],[280,90],[120,110],[100,150],[130,190],[300,200],[340,250],[300,300],[-40,300],[-90,250],[-90,60],[-50,10]] },
];

// len/wid in metres, power kW, mass kg, cdA m², dfF/dfR = lift coefficient x area (downforce)
const CARS = [
  { id: 'kestrel', name: 'Kestrel 1.6', cls: 'Club coupe', price: 6000, mass: 1100, power: 140, drive: 'F',
    grip: 1.0, cdA: 0.70, dfF: 0.04, dfR: 0.04, dur: 1.0, len: 4.25, wid: 1.72, wb: 2.56, spoiler: true, maxSteer: 0.62 },
  { id: 'vale', name: 'Vale Sport', cls: 'Sports coupe', price: 16000, mass: 1220, power: 205, drive: 'R',
    grip: 1.05, cdA: 0.66, dfF: 0.06, dfR: 0.10, dur: 1.05, len: 4.3, wid: 1.80, wb: 2.6, spoiler: true, maxSteer: 0.6 },
  { id: 'strata', name: 'Strata TR', cls: 'Touring sedan', price: 34000, mass: 1330, power: 290, drive: 'R',
    grip: 1.10, cdA: 0.68, dfF: 0.14, dfR: 0.26, dur: 1.15, len: 4.6, wid: 1.85, wb: 2.75, spoiler: true, maxSteer: 0.58 },
  { id: 'halcyon', name: 'Halcyon RS', cls: 'AWD super sedan', price: 62000, mass: 1450, power: 370, drive: 'A',
    grip: 1.15, cdA: 0.66, dfF: 0.20, dfR: 0.34, dur: 1.25, len: 4.6, wid: 1.88, wb: 2.7, spoiler: true, maxSteer: 0.56 },
  { id: 'apex', name: 'Apex GTR', cls: 'GT racer', price: 115000, mass: 1380, power: 480, drive: 'R',
    grip: 1.22, cdA: 0.62, dfF: 0.35, dfR: 0.60, dur: 1.3, len: 4.5, wid: 1.95, wb: 2.65, spoiler: true, maxSteer: 0.55 },
];

const UPGRADES = [
  { id: 'engine',  name: 'Engine',  desc: '+12% power per level' },
  { id: 'tyres',   name: 'Tyres',   desc: '+5% grip per level' },
  { id: 'brakes',  name: 'Brakes',  desc: '+12% braking per level' },
  { id: 'aero',    name: 'Aero kit', desc: '+30% downforce per level' },
  { id: 'chassis', name: 'Chassis', desc: '+15% crash strength per level' },
];
const MAX_UP = 4;

const PAINTS = ['#C80ADC', '#1f6feb', '#e5484d', '#f5a623', '#16a36a', '#f2f2f2', '#222831'];

const TIERS = [
  { name: 'Club Cup', mult: 1, bonus: [4000, 2500, 1500], ai: ['kestrel'], aiUp: 0, skill: [0.80, 0.88],
    rounds: [{ track: 'harbour', laps: 3 }, { track: 'docklands', laps: 3 }, { track: 'hillside', laps: 3 }] },
  { name: 'Regional Series', mult: 2.2, bonus: [9000, 6000, 3500], ai: ['kestrel', 'vale'], aiUp: 1, skill: [0.84, 0.92],
    rounds: [{ track: 'coastal', laps: 3 }, { track: 'hairpin', laps: 3 }, { track: 'harbour', laps: 4 }] },
  { name: 'National Touring', mult: 4, bonus: [20000, 12000, 7000], ai: ['vale', 'strata'], aiUp: 2, skill: [0.88, 0.95],
    rounds: [{ track: 'docklands', laps: 4 }, { track: 'hillside', laps: 4 }, { track: 'hairpin', laps: 4 }, { track: 'coastal', laps: 4 }] },
  { name: 'Slipstream Masters', mult: 7, bonus: [60000, 30000, 15000], ai: ['halcyon', 'apex'], aiUp: 3, skill: [0.91, 0.98],
    rounds: [{ track: 'coastal', laps: 5 }, { track: 'hairpin', laps: 5 }, { track: 'harbour', laps: 5 }, { track: 'docklands', laps: 5 }] },
];

const PRIZES = [3000, 2200, 1600, 1200, 900, 700, 500, 350, 200];
const POINTS = [25, 18, 15, 12, 10, 8, 6, 4, 2];

const DRIVERS = ['Kai Mercer', 'Lena Voss', 'Tomas Reyes', 'Aiko Tan', 'Jett Harlow', 'Priya Nand',
  'Oskar Lind', 'Remy Duval', 'Sasha Kerr', 'Nico Hale', 'Mara Quinn', 'Dev Okafor'];
const AI_COLORS = ['#1f6feb', '#e5484d', '#f5a623', '#16a36a', '#f2f2f2', '#222831', '#00a3bf', '#8a5a2b', '#ff7a00', '#5c6bc0'];

const carById = id => CARS.find(c => c.id === id);
const trackById = id => TRACKS.find(t => t.id === id);
