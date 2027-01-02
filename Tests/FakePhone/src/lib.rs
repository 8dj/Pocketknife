//! A tunnel to phone.py that the library can't tell apart from one to a real iPhone.
//! Each tunnel is a small virtual network: the library on one side, Linux on the other.

use std::{
    collections::HashMap,
    ffi::{CStr, c_char},
    net::Ipv4Addr,
    sync::atomic::{AtomicU8, Ordering},
};

use idevice::{
    rsd::{RsdHandshake, RsdService},
    tcp::adapter::Adapter,
};
use idevice_ffi::{core_device_proxy::AdapterHandle, rsd::RsdHandshakeHandle, run_sync};
use tokio::io::{AsyncReadExt, AsyncWriteExt};

static NETWORKS: AtomicU8 = AtomicU8::new(0);

/// `services` is one `name=port` per line. Needs root, for the virtual network.
///
/// # Safety
/// `services` must be a null-terminated string and the other two valid pointers.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn fake_phone_connect(
    services: *const c_char,
    adapter: *mut *mut AdapterHandle,
    handshake: *mut *mut RsdHandshakeHandle,
) -> bool {
    let list = unsafe { CStr::from_ptr(services) }.to_string_lossy();
    let services: HashMap<_, _> = list
        .lines()
        .filter_map(|line| line.split_once('='))
        .filter_map(|(name, port)| Some((name.to_owned(), port.parse().ok()?)))
        .map(|(name, port)| (name, service(port)))
        .collect();

    let number = NETWORKS.fetch_add(1, Ordering::Relaxed);
    let linux = Ipv4Addr::new(10, 231, number, 1);
    let library = Ipv4Addr::new(10, 231, number, 2);
    let Some(tun) = open_network(number, linux) else {
        return false;
    };

    let (near, far) = tokio::io::duplex(1 << 16);
    let (mut from_library, mut to_library) = tokio::io::split(far);
    let handle = run_sync(async move {
        tokio::spawn(async move {
            // The library writes packets back to back. Linux wants them one at a time.
            loop {
                let mut packet = vec![0u8; 20];
                if from_library.read_exact(&mut packet).await.is_err() {
                    break;
                }
                let length = u16::from_be_bytes([packet[2], packet[3]]) as usize;
                packet.resize(length, 0);
                if from_library.read_exact(&mut packet[20..]).await.is_err() {
                    break;
                }
                unsafe { libc::write(tun, packet.as_ptr().cast(), packet.len()) };
            }
        });
        let runtime = tokio::runtime::Handle::current();
        std::thread::spawn(move || {
            let mut packet = vec![0u8; 65_536];
            loop {
                let length = unsafe { libc::read(tun, packet.as_mut_ptr().cast(), packet.len()) };
                if length <= 0 {
                    break;
                }
                let packet = &packet[..length as usize];
                // Linux also announces itself over IPv6, which isn't part of this.
                if packet[0] >> 4 == 4 && runtime.block_on(to_library.write_all(packet)).is_err() {
                    break;
                }
            }
        });
        let mut adapter = Adapter::new(Box::new(near), library.into(), linux.into());
        // As the library does for a real iPhone.
        adapter.set_mss(8_192 - 60);
        AdapterHandle(adapter.to_async_handle())
    });

    unsafe {
        *adapter = Box::into_raw(Box::new(handle));
        *handshake = Box::into_raw(Box::new(RsdHandshakeHandle(RsdHandshake {
            services,
            protocol_version: 2,
            properties: HashMap::new(),
            uuid: "00000000-0000-0000-0000-000000000000".into(),
        })));
    }
    true
}

fn service(port: u16) -> RsdService {
    RsdService {
        entitlement: String::new(),
        port,
        uses_remote_xpc: false,
        features: None,
        service_version: None,
    }
}

fn open_network(number: u8, address: Ipv4Addr) -> Option<i32> {
    unsafe {
        let tun = libc::open(c"/dev/net/tun".as_ptr(), libc::O_RDWR);
        if tun < 0 {
            eprintln!("No /dev/net/tun. Run this as root.");
            return None;
        }
        let mut request: libc::ifreq = std::mem::zeroed();
        for (slot, letter) in request.ifr_name.iter_mut().zip(format!("phone{number}").bytes()) {
            *slot = letter as c_char;
        }
        request.ifr_ifru.ifru_flags = (libc::IFF_TUN | libc::IFF_NO_PI) as i16;
        if libc::ioctl(tun, libc::TUNSETIFF as _, &mut request) < 0 {
            return None;
        }
        let socket = libc::socket(libc::AF_INET, libc::SOCK_DGRAM, 0);
        let mut set = |command, address: Ipv4Addr| {
            let mut value: libc::sockaddr_in = std::mem::zeroed();
            value.sin_family = libc::AF_INET as _;
            value.sin_addr.s_addr = u32::from(address).to_be();
            request.ifr_ifru.ifru_addr = std::mem::transmute::<libc::sockaddr_in, libc::sockaddr>(value);
            libc::ioctl(socket, command as _, &mut request) == 0
        };
        let has_address = set(libc::SIOCSIFADDR, address) && set(libc::SIOCSIFNETMASK, Ipv4Addr::new(255, 255, 255, 252));
        // What iPhones use.
        request.ifr_ifru.ifru_mtu = 16_000;
        libc::ioctl(socket, libc::SIOCSIFMTU as _, &mut request);
        request.ifr_ifru.ifru_flags = (libc::IFF_UP | libc::IFF_RUNNING) as i16;
        let is_up = libc::ioctl(socket, libc::SIOCSIFFLAGS as _, &mut request) == 0;
        libc::close(socket);
        (has_address && is_up).then_some(tun)
    }
}
