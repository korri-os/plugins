// Tests for patch 0010's CNpuInterpPolicy (src/npu_interp_policy.hpp): when
// NPU frame interpolation engages, passes frames through, and falls back.
// nix/gamescope-check.nix compiles this against the patched source and runs it.
#include "npu_interp_policy.hpp"

#include <cstdio>
#include <cstdlib>
#include <random>

using gamescope::CNpuInterpPolicy;

static int g_nFailures = 0;

#define CHECK( cond ) do { if ( !( cond ) ) { std::fprintf( stderr, "%s:%d: CHECK(%s) failed\n", __FILE__, __LINE__, #cond ); g_nFailures++; } } while ( 0 )

static constexpr uint64_t kVblank = 16'666'667ull; // 60 Hz

struct Feed
{
	CNpuInterpPolicy policy;
	uint64_t ulNow = 1'000'000'000ull;
	CNpuInterpPolicy::Decision last;

	// One frame interval of flVblanks vblank periods.
	void Frame( double flVblanks )
	{
		ulNow += uint64_t( flVblanks * kVblank );
		last = policy.OnFrame( ulNow, kVblank );
	}
	void Frames( int n, double flVblanks ) { for ( int i = 0; i < n; i++ ) Frame( flVblanks ); }
};

static void TestFullRatePassesThrough()
{
	Feed f;
	f.Frames( 120, 1.0 );
	CHECK( !f.policy.Engaged() );
	CHECK( !f.last.bInterpolate );
	CHECK( !f.last.bCopyFrame ); // no GPU work at 60 fps
	CHECK( f.policy.Counters().ulPassthrough == 120 );
	CHECK( f.policy.Counters().ulInterpolated == 0 );
}

static void TestHalfRateEngages()
{
	Feed f;
	f.Frames( CNpuInterpPolicy::kEngageFrames - 1, 2.0 );
	CHECK( !f.policy.Engaged() );
	f.Frame( 2.0 );
	f.Frame( 2.0 );
	CHECK( f.policy.Engaged() );
	CHECK( f.policy.TakeChanged() );
	CHECK( !f.policy.TakeChanged() );
	CHECK( f.last.bInterpolate );
	CHECK( f.last.bCopyFrame );
}

static void TestJitteredHalfRateStaysEngaged()
{
	// Nested Gamescope: a frame latched one vblank late, the next one early.
	Feed f;
	std::mt19937 rng( 7 );
	const double pattern[] = { 2.0, 2.6, 1.4, 2.0, 1.8, 2.2, 2.5, 1.5 };
	for ( int i = 0; i < 400; i++ )
		f.Frame( pattern[ rng() % 8 ] );
	CHECK( f.policy.Engaged() );
}

static void TestFasterGameDisengagesQuickly()
{
	Feed f;
	f.Frames( 30, 2.0 );
	CHECK( f.policy.Engaged() );
	int nFrames = 0;
	while ( f.policy.Engaged() && nFrames < 20 )
	{
		f.Frame( 1.0 );
		nFrames++;
	}
	CHECK( !f.policy.Engaged() );
	CHECK( nFrames <= 3 );
	CHECK( !f.last.bInterpolate );
	f.Frames( 10, 1.0 );
	CHECK( !f.last.bCopyFrame );
}

static void TestPauseStartsOver()
{
	Feed f;
	f.Frames( 30, 2.0 );
	f.Frame( 30.0 ); // half a second: a loading screen
	CHECK( !f.policy.Engaged() );
	CHECK( !f.last.bInterpolate );
}

static void TestMissesCoolDownAndRecover()
{
	Feed f;
	f.Frames( 30, 2.0 );
	for ( uint32_t i = 0; i < CNpuInterpPolicy::kMaxMisses; i++ )
	{
		f.Frame( 2.0 );
		CHECK( f.last.bInterpolate );
		f.policy.OnRunResult( false, f.ulNow );
	}
	CHECK( f.policy.Counters().ulMissed == CNpuInterpPolicy::kMaxMisses );
	f.Frame( 2.0 );
	CHECK( f.policy.Engaged() );
	CHECK( f.policy.Cooling( f.ulNow ) );
	CHECK( !f.last.bInterpolate ); // shown plain while cooling down
	CHECK( f.last.bCopyFrame );
	const int nCoolFrames = int( CNpuInterpPolicy::kCooldownNs / ( 2 * kVblank ) ) + 1;
	f.Frames( nCoolFrames, 2.0 );
	CHECK( !f.policy.Cooling( f.ulNow ) );
	CHECK( f.last.bInterpolate );
	f.policy.OnRunResult( true, f.ulNow );
	CHECK( f.policy.Counters().ulInterpolated == 1 );
}

static void TestUnavailableCounts()
{
	Feed f;
	f.Frames( 30, 2.0 );
	f.policy.OnUnavailable();
	CHECK( f.policy.Counters().ulUnavailable == 1 );
	CHECK( !f.policy.WantsRepaint( f.ulNow + kVblank ) );
}

static void TestRealFrameDueOneVblankLater()
{
	Feed f;
	f.Frames( 30, 2.0 );
	CHECK( f.last.bInterpolate );
	CHECK( !f.policy.WantsRepaint( f.ulNow + 10 * kVblank ) ); // not shown yet
	f.policy.OnInterpolatedShown( f.ulNow );
	CHECK( !f.policy.WantsRepaint( f.ulNow + kVblank / 2 ) );
	CHECK( f.policy.WantsRepaint( f.ulNow + kVblank ) );
	f.policy.OnRealFramePainted();
	CHECK( !f.policy.WantsRepaint( f.ulNow + kVblank ) );
}

static void TestResetDisengages()
{
	Feed f;
	f.Frames( 30, 2.0 );
	f.policy.TakeChanged();
	f.policy.Reset();
	CHECK( !f.policy.Engaged() );
	CHECK( f.policy.TakeChanged() );
	f.Frame( 2.0 );
	CHECK( !f.last.bInterpolate );
}

int main()
{
	TestFullRatePassesThrough();
	TestHalfRateEngages();
	TestJitteredHalfRateStaysEngaged();
	TestFasterGameDisengagesQuickly();
	TestPauseStartsOver();
	TestMissesCoolDownAndRecover();
	TestUnavailableCounts();
	TestRealFrameDueOneVblankLater();
	TestResetDisengages();
	if ( g_nFailures )
	{
		std::fprintf( stderr, "npu-interp-policy: %d failures\n", g_nFailures );
		return 1;
	}
	std::printf( "npu-interp-policy: all tests passed\n" );
	return 0;
}
