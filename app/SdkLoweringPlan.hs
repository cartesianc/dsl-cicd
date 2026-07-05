{-# LANGUAGE PatternSynonyms #-}

module Main
  ( main
  ) where

import Framework.App
  ( runApp )
import Framework.Ast
  ( AppBlueprint (..)
  , EffectSystemName (..)
  , WorkflowFact (..)
  , chain
  , effectSystem
  , factItems
  , hanging
  , run
  )
import Framework.Business
  ( EffectName (..)
  , EffectTheory
  , HandlerName (..)
  , SendName (..)
  , TypeName (..)
  , capabilitiesEffect
  , capability
  , handler
  , handlerBinding
  , idempotentPolicy
  , input
  , output
  , pipeline
  , policy
  , produces
  , requires
  , theory
  , uses
  , pattern NoInput
  )
import Framework.Handler
  ( HandlerBinding (..)
  , HandlerRegistry (..)
  , HandlerResult (..)
  , RuntimeEffectEnvironment
  , RuntimeHandler (..)
  , RuntimeValue (..)
  , runtimeEffectEnvironment
  )

main :: IO ()
main =
  runApp environment effects blueprint

blueprint :: AppBlueprint
blueprint =
  AppBlueprint
    { blueprintApp =
        chain
          [ run (effectSystem freezeSeedFlow (factItems [seedBaselineFrozenFact]))
          , run (effectSystem resolveSourceFlow (factItems [bootstrapSourceResolvedFact, loweringRuleVersionedFact]))
          , run (effectSystem validateSourceFlow (factItems [trackedSourceCleanFact]))
          , run (effectSystem bootstrapGateFlow (factItems [bootstrapGatePassedFact]))
          , run (effectSystem manifestFlow (factItems [sdkLoweringManifestValidatedFact]))
          , run (effectSystem publicSurfaceFlow (factItems [sdkPublicSurfaceSelectedFact]))
          , run (effectSystem materializeFlow (factItems [sdkTreeMaterializedFact]))
          , run (effectSystem provenanceFlow (factItems [sdkProvenanceWrittenFact]))
          , run (effectSystem forbiddenSurfaceFlow (factItems [sdkForbiddenSurfaceCleanFact]))
          , run (effectSystem sdkGateFlow (factItems [sdkGatePassedFact]))
          , run (effectSystem publishCandidateFlow (factItems [sdkCandidatePublishedFact]))
          , run (effectSystem secondRunFlow (factItems [secondRunStableFact]))
          , run (effectSystem evidenceFlow (factItems [sdkLoweringEvidencePassedFact]))
          ]
    , blueprintHanging =
        hanging []
    }

effects :: EffectTheory
effects =
  theory
    [ capabilitiesEffect
        (EffectName "SdkLoweringCicdEffect")
        [ capability
            "FreezeSeedBaseline"
            [ uses freezeSeedBaseline NoInput seedBaselineRecord
            , output seedBaselineRecord
            , produces seedBaselineFrozenFact
            , handler (handlerBinding runtimeFreezeSeedBaseline "FreezeSeedBaseline" [] [seedBaselineRecord] [seedBaselineFrozenFact])
            ]
        , capability
            "ResolveBootstrapSource"
            [ requires seedBaselineFrozenFact
            , uses resolveBootstrapSource seedBaselineRecord bootstrapSourceRecord
            , input seedBaselineRecord
            , output bootstrapSourceRecord
            , produces bootstrapSourceResolvedFact
            , handler (handlerBinding runtimeResolveBootstrapSource "ResolveBootstrapSource" [seedBaselineRecord] [bootstrapSourceRecord] [bootstrapSourceResolvedFact])
            ]
        , capability
            "ResolveLoweringRuleVersion"
            [ requires seedBaselineFrozenFact
            , uses resolveLoweringRuleVersion seedBaselineRecord loweringRuleRecord
            , input seedBaselineRecord
            , output loweringRuleRecord
            , produces loweringRuleVersionedFact
            , handler (handlerBinding runtimeResolveLoweringRuleVersion "ResolveLoweringRuleVersion" [seedBaselineRecord] [loweringRuleRecord] [loweringRuleVersionedFact])
            ]
        , capability
            "ValidateTrackedSourceClean"
            [ requires bootstrapSourceResolvedFact
            , requires loweringRuleVersionedFact
            , uses validateTrackedSourceClean bootstrapSourceRecord sourceSnapshotRecord
            , input bootstrapSourceRecord
            , output sourceSnapshotRecord
            , produces trackedSourceCleanFact
            , handler (handlerBinding runtimeValidateTrackedSourceClean "ValidateTrackedSourceClean" [bootstrapSourceRecord] [sourceSnapshotRecord] [trackedSourceCleanFact])
            ]
        , capability
            "RunBootstrapReleaseGate"
            [ requires trackedSourceCleanFact
            , uses runBootstrapReleaseGate sourceSnapshotRecord bootstrapGateRecord
            , input sourceSnapshotRecord
            , output bootstrapGateRecord
            , produces bootstrapGatePassedFact
            , policy (idempotentPolicy runBootstrapReleaseGate)
            , handler (handlerBinding runtimeRunBootstrapReleaseGate "RunBootstrapReleaseGate" [sourceSnapshotRecord] [bootstrapGateRecord] [bootstrapGatePassedFact])
            ]
        , capability
            "ValidateSdkLoweringManifest"
            [ requires bootstrapGatePassedFact
            , uses validateSdkLoweringManifest bootstrapGateRecord manifestValidationRecord
            , input bootstrapGateRecord
            , output manifestValidationRecord
            , produces sdkLoweringManifestValidatedFact
            , handler (handlerBinding runtimeValidateSdkLoweringManifest "ValidateSdkLoweringManifest" [bootstrapGateRecord] [manifestValidationRecord] [sdkLoweringManifestValidatedFact])
            ]
        , capability
            "SelectSdkPublicSurface"
            [ requires sdkLoweringManifestValidatedFact
            , uses selectSdkPublicSurface manifestValidationRecord publicSurfaceRecord
            , input manifestValidationRecord
            , output publicSurfaceRecord
            , produces sdkPublicSurfaceSelectedFact
            , handler (handlerBinding runtimeSelectSdkPublicSurface "SelectSdkPublicSurface" [manifestValidationRecord] [publicSurfaceRecord] [sdkPublicSurfaceSelectedFact])
            ]
        , capability
            "MaterializeSdkTree"
            [ requires sdkPublicSurfaceSelectedFact
            , uses materializeSdkTree publicSurfaceRecord candidateTreeRecord
            , input publicSurfaceRecord
            , output candidateTreeRecord
            , produces sdkTreeMaterializedFact
            , pipeline "tracked-source-to-sdk-candidate" [sourceSnapshotRecord, manifestValidationRecord, publicSurfaceRecord, candidateTreeRecord]
            , handler (handlerBinding runtimeMaterializeSdkTree "MaterializeSdkTree" [publicSurfaceRecord] [candidateTreeRecord] [sdkTreeMaterializedFact])
            ]
        , capability
            "WriteSdkProvenance"
            [ requires sdkTreeMaterializedFact
            , uses writeSdkProvenance candidateTreeRecord provenanceRecord
            , input candidateTreeRecord
            , output provenanceRecord
            , produces sdkProvenanceWrittenFact
            , handler (handlerBinding runtimeWriteSdkProvenance "WriteSdkProvenance" [candidateTreeRecord] [provenanceRecord] [sdkProvenanceWrittenFact])
            ]
        , capability
            "ValidateSdkForbiddenSurface"
            [ requires sdkProvenanceWrittenFact
            , uses validateSdkForbiddenSurface provenanceRecord forbiddenSurfaceRecord
            , input provenanceRecord
            , output forbiddenSurfaceRecord
            , produces sdkForbiddenSurfaceCleanFact
            , handler (handlerBinding runtimeValidateSdkForbiddenSurface "ValidateSdkForbiddenSurface" [provenanceRecord] [forbiddenSurfaceRecord] [sdkForbiddenSurfaceCleanFact])
            ]
        , capability
            "RunSdkGate"
            [ requires sdkForbiddenSurfaceCleanFact
            , uses runSdkGate forbiddenSurfaceRecord sdkGateRecord
            , input forbiddenSurfaceRecord
            , output sdkGateRecord
            , produces sdkGatePassedFact
            , policy (idempotentPolicy runSdkGate)
            , handler (handlerBinding runtimeRunSdkGate "RunSdkGate" [forbiddenSurfaceRecord] [sdkGateRecord] [sdkGatePassedFact])
            ]
        , capability
            "PublishSdkCandidate"
            [ requires sdkGatePassedFact
            , uses publishSdkCandidate sdkGateRecord candidatePublicationRecord
            , input sdkGateRecord
            , output candidatePublicationRecord
            , produces sdkCandidatePublishedFact
            , handler (handlerBinding runtimePublishSdkCandidate "PublishSdkCandidate" [sdkGateRecord] [candidatePublicationRecord] [sdkCandidatePublishedFact])
            ]
        , capability
            "CompareSdkLoweringRounds"
            [ requires sdkCandidatePublishedFact
            , uses compareSdkLoweringRounds candidatePublicationRecord stabilityRecord
            , input candidatePublicationRecord
            , output stabilityRecord
            , produces secondRunStableFact
            , handler (handlerBinding runtimeCompareSdkLoweringRounds "CompareSdkLoweringRounds" [candidatePublicationRecord] [stabilityRecord] [secondRunStableFact])
            ]
        , capability
            "RunSdkLoweringEvidence"
            [ requires secondRunStableFact
            , uses runSdkLoweringEvidence stabilityRecord evidenceRecord
            , input stabilityRecord
            , output evidenceRecord
            , produces sdkLoweringEvidencePassedFact
            , handler (handlerBinding runtimeRunSdkLoweringEvidence "RunSdkLoweringEvidence" [stabilityRecord] [evidenceRecord] [sdkLoweringEvidencePassedFact])
            ]
        ]
    ]

environment :: RuntimeEffectEnvironment
environment =
  runtimeEffectEnvironment
    ( HandlerRegistry
        [ binding freezeSeedBaseline runtimeFreezeSeedBaseline seedBaselineRecord
        , binding resolveBootstrapSource runtimeResolveBootstrapSource bootstrapSourceRecord
        , binding resolveLoweringRuleVersion runtimeResolveLoweringRuleVersion loweringRuleRecord
        , binding validateTrackedSourceClean runtimeValidateTrackedSourceClean sourceSnapshotRecord
        , binding runBootstrapReleaseGate runtimeRunBootstrapReleaseGate bootstrapGateRecord
        , binding validateSdkLoweringManifest runtimeValidateSdkLoweringManifest manifestValidationRecord
        , binding selectSdkPublicSurface runtimeSelectSdkPublicSurface publicSurfaceRecord
        , binding materializeSdkTree runtimeMaterializeSdkTree candidateTreeRecord
        , binding writeSdkProvenance runtimeWriteSdkProvenance provenanceRecord
        , binding validateSdkForbiddenSurface runtimeValidateSdkForbiddenSurface forbiddenSurfaceRecord
        , binding runSdkGate runtimeRunSdkGate sdkGateRecord
        , binding publishSdkCandidate runtimePublishSdkCandidate candidatePublicationRecord
        , binding compareSdkLoweringRounds runtimeCompareSdkLoweringRounds stabilityRecord
        , binding runSdkLoweringEvidence runtimeRunSdkLoweringEvidence evidenceRecord
        ]
    )

binding :: SendName -> HandlerName -> TypeName -> HandlerBinding
binding send name outputType =
  HandlerBinding send name (traceHandler name outputType)

traceHandler :: HandlerName -> TypeName -> RuntimeHandler
traceHandler name outputType =
  RuntimeHandler
    ( \send _ _ -> do
        putStrLn ("[dsl-cicd] handler " ++ show name ++ " implements " ++ show send)
        pure (HandlerSucceeded [RuntimeValue outputType ("produced-by:" ++ show name)])
    )

freezeSeedFlow :: EffectSystemName
freezeSeedFlow = EffectSystemName "FreezeSeedBaselineFlow"

resolveSourceFlow :: EffectSystemName
resolveSourceFlow = EffectSystemName "ResolveBootstrapSourceFlow"

validateSourceFlow :: EffectSystemName
validateSourceFlow = EffectSystemName "ValidateTrackedSourceFlow"

bootstrapGateFlow :: EffectSystemName
bootstrapGateFlow = EffectSystemName "BootstrapGateFlow"

manifestFlow :: EffectSystemName
manifestFlow = EffectSystemName "ManifestValidationFlow"

publicSurfaceFlow :: EffectSystemName
publicSurfaceFlow = EffectSystemName "PublicSurfaceFlow"

materializeFlow :: EffectSystemName
materializeFlow = EffectSystemName "MaterializeSdkTreeFlow"

provenanceFlow :: EffectSystemName
provenanceFlow = EffectSystemName "ProvenanceFlow"

forbiddenSurfaceFlow :: EffectSystemName
forbiddenSurfaceFlow = EffectSystemName "ForbiddenSurfaceFlow"

sdkGateFlow :: EffectSystemName
sdkGateFlow = EffectSystemName "SdkGateFlow"

publishCandidateFlow :: EffectSystemName
publishCandidateFlow = EffectSystemName "PublishCandidateFlow"

secondRunFlow :: EffectSystemName
secondRunFlow = EffectSystemName "SecondRunStabilityFlow"

evidenceFlow :: EffectSystemName
evidenceFlow = EffectSystemName "EvidenceFlow"

seedBaselineFrozenFact :: WorkflowFact
seedBaselineFrozenFact = WorkflowFact "SeedBaselineFrozenFact"

bootstrapSourceResolvedFact :: WorkflowFact
bootstrapSourceResolvedFact = WorkflowFact "BootstrapSourceResolvedFact"

loweringRuleVersionedFact :: WorkflowFact
loweringRuleVersionedFact = WorkflowFact "LoweringRuleVersionedFact"

trackedSourceCleanFact :: WorkflowFact
trackedSourceCleanFact = WorkflowFact "TrackedSourceCleanFact"

bootstrapGatePassedFact :: WorkflowFact
bootstrapGatePassedFact = WorkflowFact "BootstrapGatePassedFact"

sdkLoweringManifestValidatedFact :: WorkflowFact
sdkLoweringManifestValidatedFact = WorkflowFact "SdkLoweringManifestValidatedFact"

sdkPublicSurfaceSelectedFact :: WorkflowFact
sdkPublicSurfaceSelectedFact = WorkflowFact "SdkPublicSurfaceSelectedFact"

sdkTreeMaterializedFact :: WorkflowFact
sdkTreeMaterializedFact = WorkflowFact "SdkTreeMaterializedFact"

sdkProvenanceWrittenFact :: WorkflowFact
sdkProvenanceWrittenFact = WorkflowFact "SdkProvenanceWrittenFact"

sdkForbiddenSurfaceCleanFact :: WorkflowFact
sdkForbiddenSurfaceCleanFact = WorkflowFact "SdkForbiddenSurfaceCleanFact"

sdkGatePassedFact :: WorkflowFact
sdkGatePassedFact = WorkflowFact "SdkGatePassedFact"

sdkCandidatePublishedFact :: WorkflowFact
sdkCandidatePublishedFact = WorkflowFact "SdkCandidatePublishedFact"

secondRunStableFact :: WorkflowFact
secondRunStableFact = WorkflowFact "SecondRunStableFact"

sdkLoweringEvidencePassedFact :: WorkflowFact
sdkLoweringEvidencePassedFact = WorkflowFact "SdkLoweringEvidencePassedFact"

seedBaselineRecord :: TypeName
seedBaselineRecord = TypeName "SeedBaselineRecord"

bootstrapSourceRecord :: TypeName
bootstrapSourceRecord = TypeName "BootstrapSourceRecord"

loweringRuleRecord :: TypeName
loweringRuleRecord = TypeName "LoweringRuleRecord"

sourceSnapshotRecord :: TypeName
sourceSnapshotRecord = TypeName "SourceSnapshotRecord"

bootstrapGateRecord :: TypeName
bootstrapGateRecord = TypeName "BootstrapGateRecord"

manifestValidationRecord :: TypeName
manifestValidationRecord = TypeName "ManifestValidationRecord"

publicSurfaceRecord :: TypeName
publicSurfaceRecord = TypeName "PublicSurfaceRecord"

candidateTreeRecord :: TypeName
candidateTreeRecord = TypeName "CandidateTreeRecord"

provenanceRecord :: TypeName
provenanceRecord = TypeName "ProvenanceRecord"

forbiddenSurfaceRecord :: TypeName
forbiddenSurfaceRecord = TypeName "ForbiddenSurfaceRecord"

sdkGateRecord :: TypeName
sdkGateRecord = TypeName "SdkGateRecord"

candidatePublicationRecord :: TypeName
candidatePublicationRecord = TypeName "CandidatePublicationRecord"

stabilityRecord :: TypeName
stabilityRecord = TypeName "StabilityRecord"

evidenceRecord :: TypeName
evidenceRecord = TypeName "EvidenceRecord"

freezeSeedBaseline :: SendName
freezeSeedBaseline = SendName "FreezeSeedBaseline"

resolveBootstrapSource :: SendName
resolveBootstrapSource = SendName "ResolveBootstrapSource"

resolveLoweringRuleVersion :: SendName
resolveLoweringRuleVersion = SendName "ResolveLoweringRuleVersion"

validateTrackedSourceClean :: SendName
validateTrackedSourceClean = SendName "ValidateTrackedSourceClean"

runBootstrapReleaseGate :: SendName
runBootstrapReleaseGate = SendName "RunBootstrapReleaseGate"

validateSdkLoweringManifest :: SendName
validateSdkLoweringManifest = SendName "ValidateSdkLoweringManifest"

selectSdkPublicSurface :: SendName
selectSdkPublicSurface = SendName "SelectSdkPublicSurface"

materializeSdkTree :: SendName
materializeSdkTree = SendName "MaterializeSdkTree"

writeSdkProvenance :: SendName
writeSdkProvenance = SendName "WriteSdkProvenance"

validateSdkForbiddenSurface :: SendName
validateSdkForbiddenSurface = SendName "ValidateSdkForbiddenSurface"

runSdkGate :: SendName
runSdkGate = SendName "RunSdkGate"

publishSdkCandidate :: SendName
publishSdkCandidate = SendName "PublishSdkCandidate"

compareSdkLoweringRounds :: SendName
compareSdkLoweringRounds = SendName "CompareSdkLoweringRounds"

runSdkLoweringEvidence :: SendName
runSdkLoweringEvidence = SendName "RunSdkLoweringEvidence"

runtimeFreezeSeedBaseline :: HandlerName
runtimeFreezeSeedBaseline = HandlerName "RuntimeFreezeSeedBaseline"

runtimeResolveBootstrapSource :: HandlerName
runtimeResolveBootstrapSource = HandlerName "RuntimeResolveBootstrapSource"

runtimeResolveLoweringRuleVersion :: HandlerName
runtimeResolveLoweringRuleVersion = HandlerName "RuntimeResolveLoweringRuleVersion"

runtimeValidateTrackedSourceClean :: HandlerName
runtimeValidateTrackedSourceClean = HandlerName "RuntimeValidateTrackedSourceClean"

runtimeRunBootstrapReleaseGate :: HandlerName
runtimeRunBootstrapReleaseGate = HandlerName "RuntimeRunBootstrapReleaseGate"

runtimeValidateSdkLoweringManifest :: HandlerName
runtimeValidateSdkLoweringManifest = HandlerName "RuntimeValidateSdkLoweringManifest"

runtimeSelectSdkPublicSurface :: HandlerName
runtimeSelectSdkPublicSurface = HandlerName "RuntimeSelectSdkPublicSurface"

runtimeMaterializeSdkTree :: HandlerName
runtimeMaterializeSdkTree = HandlerName "RuntimeMaterializeSdkTree"

runtimeWriteSdkProvenance :: HandlerName
runtimeWriteSdkProvenance = HandlerName "RuntimeWriteSdkProvenance"

runtimeValidateSdkForbiddenSurface :: HandlerName
runtimeValidateSdkForbiddenSurface = HandlerName "RuntimeValidateSdkForbiddenSurface"

runtimeRunSdkGate :: HandlerName
runtimeRunSdkGate = HandlerName "RuntimeRunSdkGate"

runtimePublishSdkCandidate :: HandlerName
runtimePublishSdkCandidate = HandlerName "RuntimePublishSdkCandidate"

runtimeCompareSdkLoweringRounds :: HandlerName
runtimeCompareSdkLoweringRounds = HandlerName "RuntimeCompareSdkLoweringRounds"

runtimeRunSdkLoweringEvidence :: HandlerName
runtimeRunSdkLoweringEvidence = HandlerName "RuntimeRunSdkLoweringEvidence"
