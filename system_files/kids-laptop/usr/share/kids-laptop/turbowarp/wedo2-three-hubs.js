// LEGO WeDo 2.0, three hubs, for TurboWarp. Load it with "Run extension without sandbox" ticked.
(function (Scratch) {
  'use strict';

  if (!Scratch.extensions.unsandboxed) {
    throw new Error('WeDo 2.0 x3 must be loaded with "Run extension without sandbox" ticked');
  }

  const uuid = (n) => `0000${n}-1212-efde-1523-785feabcd123`;
  const DEVICE_SERVICE = uuid('1523');
  const IO_SERVICE = uuid('4f0e');
  const ATTACHED_IO = uuid('1527');
  const INPUT_VALUES = uuid('1560');
  const INPUT_COMMAND = uuid('1563');
  const OUTPUT_COMMAND = uuid('1565');

  const TYPE = {MOTOR: 1, LED: 23, TILT: 34, DISTANCE: 35};
  const PIEZO_PORT = 5;
  const LED_PORT = 6;
  const BRAKE = 127;
  const TILT_THRESHOLD = 15;
  const HUB_COLORS = {1: [0, 0, 255], 2: [0, 255, 0], 3: [255, 0, 0]};

  const Cast = Scratch.Cast;
  const clamp = (value, low, high) => Math.min(high, Math.max(low, value));
  const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

  class Hub {
    constructor (number) {
      this.number = number;
      this.device = null;
      // Motor settings outlive reconnects and re-plugging.
      this.motors = [1, 2].map(() => ({power: 100, direction: 1, running: false, timer: null}));
      // Web Bluetooth allows one GATT operation per device at a time. A newer
      // command for the same target replaces the queued one, so loops cannot
      // build up a backlog.
      this.queue = new Map();
      this.reset();
    }

    reset () {
      this.ready = false;
      this.draining = false;
      this.characteristics = {};
      this.queue.clear();
      this.ports = [0, 0];
      this.tiltX = 0;
      this.tiltY = 0;
      this.distance = 0;
      for (const motor of this.motors) {
        clearTimeout(motor.timer);
        motor.running = false;
      }
    }

    async connect () {
      if (this.ready) return;
      const device = await navigator.bluetooth.requestDevice({
        filters: [{services: [DEVICE_SERVICE]}],
        optionalServices: [IO_SERVICE]
      });
      if (Object.values(hubs).some((hub) => hub !== this && hub.device === device)) {
        throw new Error('That hub is already connected under another number');
      }
      this.disconnect();
      this.device = device;
      device.addEventListener('gattserverdisconnected', this.onDisconnect);
      try {
        const server = await device.gatt.connect();
        const deviceService = await server.getPrimaryService(DEVICE_SERVICE);
        const ioService = await server.getPrimaryService(IO_SERVICE);
        const attached = await deviceService.getCharacteristic(ATTACHED_IO);
        const values = await ioService.getCharacteristic(INPUT_VALUES);
        this.characteristics[INPUT_COMMAND] = await ioService.getCharacteristic(INPUT_COMMAND);
        this.characteristics[OUTPUT_COMMAND] = await ioService.getCharacteristic(OUTPUT_COMMAND);

        values.addEventListener('characteristicvaluechanged', (e) => this.onValue(e.target.value));
        await values.startNotifications();
        attached.addEventListener('characteristicvaluechanged', (e) => this.onAttached(e.target.value));
        await attached.startNotifications();
      } catch (error) {
        this.disconnect();
        throw error;
      }
      this.ready = true;
      // LED in RGB mode, then a different colour per hub to tell them apart.
      this.send('ledMode', INPUT_COMMAND, [1, 2, LED_PORT, TYPE.LED, 1, 0, 0, 0, 0, 0, 0]);
      this.setColor(HUB_COLORS[this.number]);
    }

    disconnect () {
      const device = this.device;
      this.device = null;
      this.reset();
      if (device) {
        device.removeEventListener('gattserverdisconnected', this.onDisconnect);
        device.gatt.disconnect();
      }
    }

    onDisconnect = () => {
      console.warn(`WeDo hub ${this.number} disconnected`);
      this.disconnect();
    };

    onAttached (data) {
      const port = data.getUint8(0);
      if (port !== 1 && port !== 2) return;
      const type = data.getUint8(1) ? data.getUint8(3) : 0;
      this.ports[port - 1] = type;
      if (type !== TYPE.MOTOR) this.motors[port - 1].running = false;
      if (type === TYPE.TILT || type === TYPE.DISTANCE) {
        const unit = type === TYPE.DISTANCE ? 1 : 0;
        this.send(`sensor${port}`, INPUT_COMMAND, [1, 2, port, type, 0, 1, 0, 0, 0, unit, 1]);
      }
    }

    onValue (data) {
      const type = this.ports[data.getUint8(1) - 1];
      if (type === TYPE.DISTANCE) this.distance = data.getUint8(2);
      if (type === TYPE.TILT) {
        this.tiltX = data.getInt8(2);
        this.tiltY = data.getInt8(3);
      }
    }

    send (key, characteristic, bytes) {
      if (!this.device) return;
      this.queue.set(key, {characteristic, bytes: Uint8Array.from(bytes)});
      this.drain();
    }

    async drain () {
      if (!this.ready || this.draining) return;
      this.draining = true;
      const device = this.device;
      while (this.device === device && this.queue.size) {
        const [key, {characteristic, bytes}] = this.queue.entries().next().value;
        this.queue.delete(key);
        const target = this.characteristics[characteristic];
        try {
          if (target.properties.write) await target.writeValueWithResponse(bytes);
          else await target.writeValueWithoutResponse(bytes);
        } catch (error) {
          console.warn(`WeDo hub ${this.number} write failed`, error);
        }
      }
      if (this.device === device) this.draining = false;
    }

    setColor (rgb) {
      this.send('led', OUTPUT_COMMAND, [LED_PORT, 4, 3, ...rgb]);
    }

    writeMotor (index, value) {
      this.send(`motor${index}`, OUTPUT_COMMAND, [index + 1, 1, 1, value]);
    }

    // The hub ignores motor power below 30, so 1-100 maps onto 30-100.
    motorOn (index) {
      const motor = this.motors[index];
      clearTimeout(motor.timer);
      if (this.ports[index] !== TYPE.MOTOR) return;
      motor.running = motor.power > 0;
      const power = motor.power > 0 ? Math.round(30 + motor.power * 0.7) : 0;
      this.writeMotor(index, power * motor.direction);
    }

    motorOff (index, value = 0) {
      const motor = this.motors[index];
      clearTimeout(motor.timer);
      motor.running = false;
      if (this.ports[index] === TYPE.MOTOR) this.writeMotor(index, value);
    }

    motorOnFor (index, ms) {
      const motor = this.motors[index];
      this.motorOn(index);
      motor.timer = setTimeout(() => {
        this.motorOff(index, BRAKE);
        motor.timer = setTimeout(() => this.motorOff(index), 1000);
      }, ms);
    }

    stopAll () {
      this.motorOff(0);
      this.motorOff(1);
      this.send('tone', OUTPUT_COMMAND, [PIEZO_PORT, 3]);
    }

    angle (direction) {
      switch (direction) {
      case 'up': return -this.tiltY;
      case 'down': return this.tiltY;
      case 'left': return -this.tiltX;
      case 'right': return this.tiltX;
      default: return 0;
      }
    }

    isTilted (direction) {
      const directions = direction === 'any' ? ['up', 'down', 'left', 'right'] : [direction];
      return directions.some((d) => this.angle(d) >= TILT_THRESHOLD);
    }
  }

  const hubs = {1: new Hub(1), 2: new Hub(2), 3: new Hub(3)};
  const hubOf = (args) => hubs[Cast.toNumber(args.HUB)];
  const motorsOf = (args) => ({'motor A': [0], 'motor B': [1]}[args.MOTOR] || [0, 1]);
  const forEachMotor = (args, callback) => {
    const hub = hubOf(args);
    if (hub) motorsOf(args).forEach((index) => callback(hub, index, hub.motors[index]));
  };

  const connect = async (number) => {
    try {
      await hubs[number].connect();
    } catch (error) {
      // NotFoundError: the chooser was closed without picking a hub.
      if (error.name !== 'NotFoundError') alert(`Hub ${number}: ${error.message}`);
    }
  };

  const HUB = {type: Scratch.ArgumentType.STRING, menu: 'hub', defaultValue: '1'};
  const MOTOR = {type: Scratch.ArgumentType.STRING, menu: 'motor', defaultValue: 'motor'};
  const number = (defaultValue) => ({type: Scratch.ArgumentType.NUMBER, defaultValue});
  const choice = (menu, defaultValue) => ({type: Scratch.ArgumentType.STRING, menu, defaultValue});
  const block = (blockType, opcode, text, args = {}) => ({blockType, opcode, text, arguments: args});
  const {BlockType} = Scratch;
  const command = (...rest) => block(BlockType.COMMAND, ...rest);
  const button = (text, func) => ({blockType: BlockType.BUTTON, text, func});

  class WeDo2ThreeHubs {
    getInfo () {
      return {
        id: 'wedo2x3',
        name: 'WeDo 2.0 x3',
        color1: '#0FBD8C',
        blocks: [
          button('connect hub 1', 'connect1'),
          button('connect hub 2', 'connect2'),
          button('connect hub 3', 'connect3'),
          button('disconnect all hubs', 'disconnectAll'),
          block(BlockType.BOOLEAN, 'isConnected', 'hub [HUB] connected?', {HUB}),
          '---',
          command('motorOnFor', 'turn [MOTOR] on hub [HUB] on for [SECONDS] seconds',
            {MOTOR, HUB, SECONDS: number(1)}),
          command('motorOn', 'turn [MOTOR] on hub [HUB] on', {MOTOR, HUB}),
          command('motorOff', 'turn [MOTOR] on hub [HUB] off', {MOTOR, HUB}),
          command('setPower', 'set [MOTOR] power on hub [HUB] to [POWER]', {MOTOR, HUB, POWER: number(100)}),
          command('setDirection', 'set [MOTOR] direction on hub [HUB] to [DIRECTION]',
            {MOTOR, HUB, DIRECTION: choice('direction', 'this way')}),
          '---',
          command('setLight', 'set light on hub [HUB] to [HUE]', {HUB, HUE: number(50)}),
          command('playNote', 'play note [NOTE] on hub [HUB] for [SECONDS] seconds',
            {HUB, NOTE: number(60), SECONDS: number(0.5)}),
          '---',
          {
            ...block(BlockType.HAT, 'whenDistance', 'when distance on hub [HUB] [OP] [VALUE]',
              {HUB, OP: choice('op', '<'), VALUE: number(50)}),
            isEdgeActivated: true
          },
          {
            ...block(BlockType.HAT, 'whenTilted', 'when hub [HUB] tilted [DIRECTION]',
              {HUB, DIRECTION: choice('tiltAny', 'any')}),
            isEdgeActivated: true
          },
          block(BlockType.REPORTER, 'getDistance', 'distance on hub [HUB]', {HUB}),
          block(BlockType.BOOLEAN, 'isTilted', 'hub [HUB] tilted [DIRECTION]?',
            {HUB, DIRECTION: choice('tiltAny', 'any')}),
          block(BlockType.REPORTER, 'getTilt', 'tilt angle [DIRECTION] on hub [HUB]',
            {HUB, DIRECTION: choice('tilt', 'up')})
        ],
        menus: {
          hub: {acceptReporters: true, items: ['1', '2', '3']},
          motor: {acceptReporters: true, items: ['motor', 'motor A', 'motor B', 'all motors']},
          direction: {acceptReporters: true, items: ['this way', 'that way', 'reverse']},
          op: {acceptReporters: true, items: ['<', '>']},
          tilt: {acceptReporters: true, items: ['up', 'down', 'left', 'right']},
          tiltAny: {acceptReporters: true, items: ['any', 'up', 'down', 'left', 'right']}
        }
      };
    }

    connect1 () { return connect(1); }
    connect2 () { return connect(2); }
    connect3 () { return connect(3); }

    disconnectAll () {
      Object.values(hubs).forEach((hub) => hub.disconnect());
    }

    isConnected (args) {
      return Boolean(hubOf(args)?.ready);
    }

    async motorOnFor (args) {
      const ms = clamp(Cast.toNumber(args.SECONDS), 0, 15) * 1000;
      forEachMotor(args, (hub, index) => hub.motorOnFor(index, ms));
      await sleep(ms);
    }

    motorOn (args) {
      forEachMotor(args, (hub, index) => hub.motorOn(index));
      return sleep(100);
    }

    motorOff (args) {
      forEachMotor(args, (hub, index) => hub.motorOff(index));
      return sleep(100);
    }

    setPower (args) {
      forEachMotor(args, (hub, index, motor) => {
        motor.power = clamp(Cast.toNumber(args.POWER), 0, 100);
        hub.motorOn(index);
      });
      return sleep(100);
    }

    setDirection (args) {
      forEachMotor(args, (hub, index, motor) => {
        const direction = {'this way': 1, 'that way': -1, 'reverse': -motor.direction}[args.DIRECTION];
        if (!direction) return;
        motor.direction = direction;
        if (!motor.running) return;
        // Change direction without cancelling a timed run.
        const timer = motor.timer;
        motor.timer = null;
        hub.motorOn(index);
        motor.timer = timer;
      });
      return sleep(100);
    }

    setLight (args) {
      const hue = ((Cast.toNumber(args.HUE) % 100) + 100) % 100 * 3.6;
      const channel = (n) => {
        const k = (n + hue / 60) % 6;
        return Math.floor(255 * (1 - Math.max(0, Math.min(k, 4 - k, 1))));
      };
      hubOf(args)?.setColor([channel(5), channel(3), channel(1)]);
      return sleep(100);
    }

    async playNote (args) {
      const ms = Math.round(clamp(Cast.toNumber(args.SECONDS), 0, 3) * 1000);
      if (ms === 0) return; // the hub plays a 0 ms tone forever
      const note = clamp(Cast.toNumber(args.NOTE), 25, 125);
      const tone = Math.round(440 * Math.pow(2, (note - 69) / 12));
      hubOf(args)?.send('tone', OUTPUT_COMMAND, [PIEZO_PORT, 2, 4, tone, tone >> 8, ms, ms >> 8]);
      await sleep(ms);
    }

    getDistance (args) {
      return hubOf(args)?.distance ?? 0;
    }

    whenDistance (args) {
      const hub = hubOf(args);
      if (!hub || !hub.ports.includes(TYPE.DISTANCE)) return false;
      const value = Cast.toNumber(args.VALUE);
      return args.OP === '>' ? hub.distance > value : hub.distance < value;
    }

    isTilted (args) {
      return Boolean(hubOf(args)?.isTilted(args.DIRECTION));
    }

    whenTilted (args) {
      return this.isTilted(args);
    }

    getTilt (args) {
      return hubOf(args)?.angle(args.DIRECTION) ?? 0;
    }
  }

  Scratch.vm.runtime.on('PROJECT_STOP_ALL', () => {
    Object.values(hubs).forEach((hub) => hub.stopAll());
  });

  Scratch.extensions.register(new WeDo2ThreeHubs());
})(Scratch);
